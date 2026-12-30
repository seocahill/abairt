require "test_helper"

# Going through the assistant's suggestions with it: listing those waiting
# and accepting one on the admin's word (list_pending_suggestions,
# accept_suggestion), with the review page's checks and a record that it was
# decided through the assistant.
class SuggestionToolsTest < ActiveSupport::TestCase
  include RepeatedLines

  setup do
    @admin = users(:admin)
    @context = {user: @admin, host: "example.com"}
    build_repeated_lines
    @text = Transcription::SuggestCorrection.new(@spoken, by: @admin, text: "the corrected line").tap(&:call).candidate
    @supersede = proposed_supersession
  end

  def list(**args) = ListPendingSuggestionsTool.call(server_context: @context, **args).structured_content

  def accept(candidate, context: @context, **args)
    AcceptSuggestionTool.call(server_context: context, suggestion_id: candidate.id, **args)
  end

  test "lists the suggestions waiting, oldest first, with what each would change" do
    content = list

    assert_equal 2, content[:total]
    text, supersede = content[:suggestions]
    assert_equal [@text.id, "text", @spoken.id, false], text.values_at("suggestion_id", "kind", "entry_id", "entry_confirmed")
    assert_equal({current: "the line spoken here", suggested: "the corrected line"}, text["text"])
    assert_equal "supersede", supersede["kind"]
    assert_equal @kept.id, supersede["supersede"][:retained_entry_id]
    assert_match %r{\Ahttp://example.com/transcription_runs/\d+#transcription_candidate_#{@text.id}\z}, text["review_url"]
  end

  test "leaves out decided suggestions and machine re-transcriptions, and filters" do
    @supersede.dismiss(by: @admin)
    run = @recording.transcription_runs.create!(requested_by: @admin, status: :ready, fotheidil_video_id: "video-1", started_at: Time.current, finished_at: Time.current)
    run.transcription_candidates.create!(dictionary_entry: @first_voice, kind: :differs, word_or_phrase: "machine text", region_start: 30, region_end: 33)

    assert_equal [@text.id], list[:suggestions].pluck("suggestion_id")
    assert_empty list(kind: "times")[:suggestions]
    assert_empty list(voice_recording_id: voice_recordings(:one).id)[:suggestions]
  end

  test "accepting a text suggestion replaces the Irish, recorded against the admin through the assistant" do
    response = accept(@text, current_text: "the line spoken here")

    assert_not response.error?, response.content.inspect
    content = response.structured_content
    assert_equal ["accepted", "assistant", @admin.name], content[:suggestion].values_at("status", "decided_through", "decided_by")
    assert_equal "the corrected line", @spoken.reload.word_or_phrase
    version = @spoken.versions.last
    assert_equal [@admin.id.to_s, Transcription::SuggestCorrection::VIA_ACCEPTED], [version.whodunnit, version.via]
    assert_equal TranscriptionCandidate::VIA_ASSISTANT, @text.reload.resolved_via
  end

  test "a text suggestion needs the text that was read, and refuses if the line changed since" do
    response = accept(@text)
    assert response.error?
    assert_match(/Pass current_text/, response.content.first[:text])

    response = accept(@text, current_text: "what it said before someone corrected it")
    assert response.error?
    assert_match(/changed since/, response.content.first[:text])
    assert @text.reload.pending?
    assert_equal "the line spoken here", @spoken.reload.word_or_phrase
  end

  test "accepting a supersession supersedes the line, with the same checks as the page" do
    @kept.update!(translation: "changed after the proposal")

    response = accept(@supersede)
    assert response.error?
    assert_match(/changed since this was proposed/, response.content.first[:text])

    @supersede = proposed_supersession
    response = accept(@supersede)
    assert_not response.error?, response.content.inspect
    assert_equal @kept.id, @repeat.reload.superseded_by_id
    assert_equal "assistant", response.structured_content[:suggestion]["decided_through"]
    assert_match(/Undo on the review page/, response.structured_content[:note])
  end

  test "accepting new times cuts their clip and records it through the assistant" do
    @recording.media.attach(io: File.open(file_fixture("test-recording.mp3")), filename: "test-recording.mp3", content_type: "audio/mpeg")
    line = repeated_line("a displaced line", 9.1, 13.8)
    retime = Transcription::ProposeRetime.new(line, by: @admin, expected_start: 9.1, expected_end: 13.8,
      region_start: 12.5, region_end: 17.25, evidence: "The words start at 12.5s").tap(&:call).candidate

    response = accept(retime)

    assert_not response.error?, response.content.inspect
    assert_equal [12.5, 17.25], [line.reload.region_start.to_f, line.region_end.to_f]
    assert_equal [TranscriptionCandidate::VIA_ASSISTANT, line.media.blob.id], [retime.reload.resolved_via, retime.media_blob_id]
    assert_equal "times", response.structured_content[:suggestion]["kind"]
  end

  test "a confirmed line, a decided suggestion, a re-transcription and a non-reviewer are refused" do
    @spoken.update_columns(accuracy_status: DictionaryEntry.accuracy_statuses[:confirmed])
    assert_match(/confirmed/, accept(@text, current_text: "the line spoken here").content.first[:text])

    @supersede.dismiss(by: @admin)
    assert_match(/already been dismissed/, accept(@supersede).content.first[:text])

    run = @recording.transcription_runs.create!(requested_by: @admin, status: :ready, fotheidil_video_id: "video-1", started_at: Time.current, finished_at: Time.current)
    machine = run.transcription_candidates.create!(dictionary_entry: @first_voice, kind: :differs, word_or_phrase: "machine text", region_start: 30, region_end: 33)
    assert accept(machine, current_text: "the first voice").error?
    assert_equal "the first voice", @first_voice.reload.word_or_phrase

    @spoken.update_columns(accuracy_status: DictionaryEntry.accuracy_statuses[:unconfirmed])
    response = accept(@text, context: {user: users(:two), host: "example.com"}, current_text: "the line spoken here")
    assert_match(/not authorized/, response.content.first[:text])
    assert @text.reload.pending?
  end

  test "the review card says it was accepted through the assistant" do
    accept(@supersede)

    html = ApplicationController.render(partial: "transcription_candidates/candidate",
      locals: {candidate: @supersede.reload, audio_url: nil, seen_at: Time.current, current_user: @admin})
    assert_includes html, "#{@admin.name}, through the assistant"
  end
end
