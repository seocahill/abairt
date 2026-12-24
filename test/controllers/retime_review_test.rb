require "test_helper"

# Reviewing the assistant's new times for a line on the run page: what the
# reviewer sees, using and undoing them, and who may.
class RetimeReviewTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:admin)
    @owner = users(:two)
    @recording = voice_recordings(:two)
    @recording.dictionary_entries.destroy_all
    @recording.update!(duration_seconds: 60.012)
    @recording.media.attach(io: File.open(file_fixture("test-recording.mp3")), filename: "test-recording.mp3", content_type: "audio/mpeg")
    @before = line("tús", 4.0, 8.9)
    @entry = line("líne as áit", 9.1, 13.8)
    @after = line("an chéad líne eile", 17.0, 21.0)
    @entry.media.attach(io: File.open(file_fixture("sample.mp3")), filename: "old.mp3", content_type: "audio/mpeg")
    proposal = Transcription::ProposeRetime.new(@entry, by: @admin, expected_start: 9.1, expected_end: 13.8,
      region_start: 12.5, region_end: 17.25, evidence: "The words start at 12.5s")
    assert proposal.call, proposal.error
    @candidate = proposal.candidate
    Flipper.enable(:f133_retranscribe)
  end

  def line(text, from, to)
    DictionaryEntry.create!(voice_recording: @recording, owner: @owner, word_or_phrase: text, translation: "English", region_start: from, region_end: to)
  end

  def sign_in_as(user)
    ApplicationController.any_instance.stubs(:current_user).returns(user)
  end

  def use_new_times
    patch transcription_candidate_url(@candidate), params: {transcription_candidate: {status: "accepted"}, seen_at: Time.current.to_r.to_s}
  end

  test "the reviewer sees the times now and proposed, the evidence and the lines around" do
    sign_in_as @admin
    get transcription_run_url(@candidate.transcription_run)

    assert_response :success
    assert_select "[data-testid=retime-before]", text: /0:09.10 – 0:13.80/
    assert_select "[data-testid=retime-after]", text: /0:12.50 – 0:17.25/
    assert_select "[data-testid=retime-evidence]", text: /The words start at 12.5s/
    assert_select "[data-testid=retime-neighbours] li", text: /an chéad líne eile/ do |items|
      assert_match(/overlaps/, items.first.text)
    end
    assert_select "button[aria-label='Play its clip now'][data-audio-player-url-value*='old.mp3']"
    assert_select "button[aria-label='Play the proposed times'][data-audio-player-start-value='12.5']"
    assert_select "button", text: "Use new times"
  end

  test "a confirmed line can't be retimed from the page until it is deconfirmed" do
    @entry.update!(accuracy_status: :confirmed)
    sign_in_as @admin
    get transcription_run_url(@candidate.transcription_run)

    assert_select "button", text: "Use new times", count: 0
    assert_select "p", text: /deconfirm it first to change its times/
  end

  test "using the new times publishes them with a new clip" do
    sign_in_as @admin
    use_new_times

    @entry.reload
    assert_equal [12.5, 17.25], [@entry.region_start.to_f, @entry.region_end.to_f]
    assert_not_equal "old.mp3", @entry.media.filename.to_s
    assert @candidate.reload.accepted?
  end

  test "a recording's owner can't use the assistant's new times, and nothing changes" do
    sign_in_as @owner
    use_new_times

    assert_equal 9.1, @entry.reload.region_start.to_f
    assert_equal "old.mp3", @entry.media.filename.to_s
    assert @candidate.reload.pending?
  end

  test "undoing puts back the old times and clip, and only a reviewer may" do
    sign_in_as @admin
    use_new_times

    sign_in_as @owner
    post transcription_candidate_reversion_url(@candidate)
    assert @candidate.reload.accepted?

    sign_in_as @admin
    post transcription_candidate_reversion_url(@candidate)
    assert_redirected_to transcription_run_url(@candidate.transcription_run, anchor: "transcription_candidate_#{@candidate.id}")
    assert_equal "The line's earlier times and clip are back.", flash[:notice]
    assert_equal [9.1, "old.mp3"], [@entry.reload.region_start.to_f, @entry.media.filename.to_s]

    follow_redirect!
    assert_select "[data-testid=retime-status]", text: "Undone"
  end

  test "undo that can't be done says why" do
    sign_in_as @admin
    use_new_times
    @entry.reload.update!(accuracy_status: :confirmed)

    post transcription_candidate_reversion_url(@candidate)
    assert_match(/Deconfirm it first/, flash[:alert])
    assert @candidate.reload.accepted?
  end

  test "once confirmed again, the API and the recording page give the new times and the new clip" do
    sign_in_as @admin
    use_new_times
    @entry.reload.update!(accuracy_status: :confirmed)
    api_user = users(:one).tap { it.regenerate_api_token && it.save! }

    get api_transcription_url(@entry), headers: {"Authorization" => "Bearer #{api_user.api_token}"}
    body = response.parsed_body
    assert_equal [12.5, 17.25], [body["region_start"], body["region_end"]]
    assert_equal @entry.media.blob, @candidate.reload.media_blob
    assert_includes body["audio_url"], @entry.media.blob.signed_id
    assert_includes body["web_url"], "t=12.5"
  end
end
