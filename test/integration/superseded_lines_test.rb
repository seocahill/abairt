require "test_helper"

# A superseded line is left out wherever lines are shown, searched, counted
# or trained on, and is still kept, reachable and restorable. Two people
# speaking at once are both kept. On the shape of recording 120 around 146s.
class SupersededLinesTest < ActionDispatch::IntegrationTest
  include RepeatedLines

  setup do
    @admin = users(:admin)
    build_repeated_lines
    @candidate = proposed_supersession
    assert Transcription::AcceptSupersession.call(@candidate, by: @admin)
  end

  def shown_ids(lines) = lines.pluck("id")

  test "the read-along's regions leave out the superseded line and keep lines spoken at once" do
    get regions_voice_recording_url(@recording)

    ids = shown_ids(JSON.parse(response.body))
    assert_not_includes ids, @repeat.id
    assert_includes ids, @spoken.id, "the line spoken at 146s plays alone there now"
    assert_includes ids, @kept.id
    assert_includes ids, @first_voice.id
    assert_includes ids, @second_voice.id
  end

  test "captions leave it out" do
    get subtitles_voice_recording_url(@recording, lang: "ga")

    assert_response :success
    assert_includes response.body, "the line spoken here"
    assert_includes response.body, "the repeated words"
    assert_not_includes response.body, "The repeated words."
    assert_not_includes response.body, "00:02:26.730"
  end

  test "the recording's page lists and regions leave it out" do
    get voice_recording_url(@recording)

    assert_response :success
    assert_includes response.body, "the line spoken here"
    assert_not_includes response.body, "The repeated words."
  end

  test "undoing brings it back to the read-along" do
    Transcription::RevertSupersession.call(@candidate.reload, by: @admin)

    get regions_voice_recording_url(@recording)
    assert_includes shown_ids(JSON.parse(response.body)), @repeat.id
  end

  test "the transcript API and its line count leave it out" do
    user = users(:one)
    user.regenerate_api_token
    @recording.media.attach(io: StringIO.new("audio"), filename: "story.mp3", content_type: "audio/mpeg")
    auth = {"Authorization" => "Bearer #{user.api_token}"}

    get api_voice_recording_url(@recording, unchecked: true), headers: auth
    lines = JSON.parse(response.body)["lines"]
    assert_equal 4, lines.size
    assert_not_includes lines.pluck("irish"), "The repeated words."

    get api_voice_recordings_url, headers: auth
    summary = JSON.parse(response.body)["recordings"].find { |recording| recording["id"] == @recording.id }
    assert_equal 4, summary["lines_count"]

    @repeat.update_columns(accuracy_status: DictionaryEntry.accuracy_statuses[:confirmed])
    get api_transcriptions_url, headers: auth
    assert_not_includes JSON.parse(response.body)["entries"].pluck("id"), @repeat.id
    get api_transcription_url(@repeat), headers: auth
    assert_response :not_found
  end

  test "dictionary search leaves it out" do
    get dictionary_entries_url(search: "repeated words", show_all: "1", format: :json)

    ids = shown_ids(JSON.parse(response.body))
    assert_includes ids, @kept.id
    assert_not_includes ids, @repeat.id
  end

  test "counts, queues, training and evaluation data leave it out" do
    @repeat.update_columns(accuracy_status: DictionaryEntry.accuracy_statuses[:confirmed])
    @kept.update_columns(accuracy_status: DictionaryEntry.accuracy_statuses[:confirmed])
    users(:four).update_columns(role: User.roles[:speaker])

    assert_includes DictionaryEntry.asr_eval_candidates, @kept
    assert_not_includes DictionaryEntry.asr_eval_candidates, @repeat
    assert_equal 4, RecordingProgress.new([@recording]).for(@recording).lines
    assert_equal 4, CheckQueue.new(@recording).total
    [@repeat, @kept].each { |line| line.update_columns(quality: DictionaryEntry.qualities[:good]) }
    fine_tuning = FineTuningService.new.send(:entries)
    assert_includes fine_tuning, @kept
    assert_not_includes fine_tuning, @repeat
    assert_equal 5, @recording.reload.dictionary_entries_count, "the counter still counts every row, so the import never re-creates it"
  end

  test "its own page still opens and says which line is kept" do
    get dictionary_entry_url(@repeat)

    assert_response :success
    assert_select "[data-testid=superseded-notice]", text: /repeats line #{@kept.id}/ do
      assert_select "a[href=?]", dictionary_entry_path(@kept)
    end
  end

  test "restoring an earlier version keeps it superseded" do
    ApplicationController.any_instance.stubs(:current_user).returns(@admin)
    Current.stubs(:user).returns(@admin)
    version = @repeat.versions.reorder(:id).last

    post reify_url, params: {version_id: version.id}

    assert_equal @kept.id, @repeat.reload.superseded_by_id
  end
end
