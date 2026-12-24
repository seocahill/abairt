require "test_helper"

# Reviewing a line the assistant proposed superseding, on the run page: what
# the reviewer sees, accepting and undoing it, and who may.
class SupersessionReviewTest < ActionDispatch::IntegrationTest
  include RepeatedLines

  setup do
    @admin = users(:admin)
    build_repeated_lines
    @candidate = proposed_supersession(evidence: "Repeats the earlier line where another is spoken")
    Flipper.enable(:f133_retranscribe)
  end

  def sign_in_as(user)
    ApplicationController.any_instance.stubs(:current_user).returns(user)
  end

  def accept
    patch transcription_candidate_url(@candidate), params: {transcription_candidate: {status: "accepted"}, seen_at: Time.current.to_r.to_s}
  end

  test "the reviewer sees both lines, their clips and moments, the evidence and what else is shown there" do
    sign_in_as @admin
    get transcription_run_url(@candidate.transcription_run)

    assert_response :success
    assert_select "[data-testid=supersede-duplicate]" do
      assert_select "button[aria-label=?][data-audio-player-url-value*='#{@repeat.id}.mp3']", "Play line #{@repeat.id}'s clip"
      assert_select "button[data-audio-player-start-value='146.73'][data-audio-player-end-value='148.78']"
      assert_select "a[href=?]", voice_recording_path(@recording, t: 146.73), text: "2:26.73 – 2:28.78"
      assert_select "[data-testid=entry-notes]", text: /note on The repeated words./
    end
    assert_select "[data-testid=supersede-retained]" do
      assert_select "button[aria-label=?]", "Play line #{@kept.id}'s clip"
      assert_select "dd", text: users(:two).name
      assert_select "[data-testid=entry-notes]", text: /note on the repeated words/
    end
    assert_select "[data-testid=supersede-evidence]", text: /Repeats the earlier line/
    assert_select "[data-testid=supersede-same-time] li", text: /the line spoken here/
    assert_select "button", text: "Supersede by line #{@kept.id}"
    assert_select "[data-testid=credit-warning]", count: 0
  end

  test "a credited line carries a warning" do
    @repeat.update!(translator: users(:two))
    @candidate = proposed_supersession

    sign_in_as @admin
    get transcription_run_url(@candidate.transcription_run)

    assert_select "[data-testid=credit-warning]", text: /#{users(:two).name} translated this line/
  end

  test "a confirmed line can't be superseded from the page" do
    @repeat.update_columns(accuracy_status: DictionaryEntry.accuracy_statuses[:confirmed])

    sign_in_as @admin
    get transcription_run_url(@candidate.transcription_run)

    assert_select "button", text: /Supersede by line/, count: 0
    assert_select "p", text: /deconfirm it first/
  end

  test "other proposals over the same stretch are listed with it" do
    retime = Transcription::ProposeRetime.new(@spoken, by: @admin, expected_start: 146.62, expected_end: 148.85,
      region_start: 146.5, region_end: 148.9, evidence: "x")
    assert retime.call, retime.error

    sign_in_as @admin
    get transcription_run_url(@candidate.transcription_run)

    assert_select "[data-testid=supersede-related] a[href=?]", "#transcription_candidate_#{retime.candidate.id}"
  end

  test "accepting supersedes it, and undo brings it back" do
    sign_in_as @admin
    accept

    assert_redirected_to transcription_run_url(@candidate.transcription_run)
    assert @repeat.reload.superseded?
    follow_redirect!
    assert_select "[data-testid=supersede-status]", text: "Superseded"

    post transcription_candidate_reversion_url(@candidate)

    assert_redirected_to transcription_run_url(@candidate.transcription_run, anchor: "transcription_candidate_#{@candidate.id}")
    assert_equal "The line is back in the read-along, captions and search.", flash[:notice]
    assert_not @repeat.reload.superseded?
    assert @candidate.reload.reverted?
  end

  test "accepting from the page replaces the card in place" do
    sign_in_as @admin
    patch transcription_candidate_url(@candidate, format: :turbo_stream),
      params: {transcription_candidate: {status: "accepted"}, seen_at: Time.current.to_r.to_s}

    assert_response :success
    assert_select "turbo-stream[action=replace][target=?]", "transcription_candidate_#{@candidate.id}" do
      assert_select "template [data-testid=supersede-status]", text: "Superseded"
      assert_select "template button", text: "Undo"
    end
    assert @repeat.reload.superseded?
  end

  test "a stale proposal is refused on the page and changes nothing" do
    @kept.update!(translation: "changed meanwhile")

    sign_in_as @admin
    accept

    assert_match(/The line it would keep has changed since this was proposed/, flash[:alert])
    assert_not @repeat.reload.superseded?
  end

  test "accept all leaves it for a person" do
    sign_in_as @admin
    post transcription_run_acceptance_url(@candidate.transcription_run), params: {seen_at: Time.current.to_r.to_s, candidate_ids: [@candidate.id]}

    assert @candidate.reload.pending?
    assert_not @repeat.reload.superseded?
  end

  test "only those who may review the run may accept or undo" do
    sign_in_as users(:two)
    accept

    assert @candidate.reload.pending?
    assert_not @repeat.reload.superseded?

    Transcription::AcceptSupersession.call(@candidate, by: @admin)
    post transcription_candidate_reversion_url(@candidate)
    assert @repeat.reload.superseded?
  end
end
