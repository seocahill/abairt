require "test_helper"

class ListRejectedSuggestionsToolTest < ActiveSupport::TestCase
  setup do
    @admin = users(:admin)
    @context = {user: @admin, host: "example.com"}
  end

  def suggestion(recording, text, suggested)
    entry = DictionaryEntry.create!(voice_recording: recording, owner: users(:one), word_or_phrase: text, region_start: 1, region_end: 2, added_in_review: true)
    Transcription::SuggestCorrection.new(entry, by: @admin, text: suggested).tap(&:call).candidate
  end

  def call(**args)
    ListRejectedSuggestionsTool.call(server_context: @context, **args)
  end

  test "lists rejected suggestions with what was suggested, what the line reads and why, newest first" do
    older = suggestion(voice_recordings(:one), "Bhí sé ag cur", "Bhí sé ag cur báistí")
    older.dismiss(by: @admin, note: "He says 'ag cur' here")
    older.update_columns(resolved_at: 2.days.ago)
    newer = suggestion(voice_recordings(:two), "Tá sé fuar", "Tá sé an-fhuar")
    newer.dismiss(by: @admin)
    suggestion(voice_recordings(:two), "Tá sé te", "Tá sé an-te") # still waiting

    response = call

    assert_not response.error?
    rows = response.structured_content[:suggestions]
    assert_equal [newer.dictionary_entry_id, older.dictionary_entry_id], rows.pluck("entry_id")
    assert_equal({"suggested" => "Bhí sé ag cur báistí", "current" => "Bhí sé ag cur", "reason" => "He says 'ag cur' here",
      "voice_recording_id" => voice_recordings(:one).id, "rejected_by" => @admin.name},
      rows.last.slice("suggested", "current", "reason", "voice_recording_id", "rejected_by"))
  end

  test "filters by recording, since and having a reason" do
    old = suggestion(voice_recordings(:one), "Bhí sé ag cur", "Bhí sé ag cur báistí")
    old.dismiss(by: @admin, note: "Listen again")
    old.update_columns(resolved_at: 10.days.ago)
    recent = suggestion(voice_recordings(:two), "Tá sé fuar", "Tá sé an-fhuar")
    recent.dismiss(by: @admin)

    ids = ->(**args) { call(**args).structured_content[:suggestions].pluck("entry_id") }
    assert_equal [old.dictionary_entry_id], ids.call(voice_recording_id: voice_recordings(:one).id)
    assert_equal [recent.dictionary_entry_id], ids.call(since: 2.days.ago.to_date.iso8601)
    assert_equal [old.dictionary_entry_id], ids.call(with_reason: true)
  end

  test "a garbled since is an error" do
    assert call(since: "last week").error?
  end
end
