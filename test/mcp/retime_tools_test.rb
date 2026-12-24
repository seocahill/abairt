require "test_helper"

class RetimeToolsTest < ActiveSupport::TestCase
  setup do
    @admin = users(:admin)
    @context = {user: @admin, host: "example.com"}
    @recording = voice_recordings(:two)
    @recording.update!(duration_seconds: 60.0)
    @entry = DictionaryEntry.create!(voice_recording: @recording, owner: users(:two), word_or_phrase: "líne", region_start: 9.1, region_end: 13.8, added_in_review: true)
  end

  def propose(**args)
    ProposeRetimeTool.call(server_context: @context, id: @entry.id, expected_start: 9.1, expected_end: 13.8,
      start: 12.5, end: 17.25, evidence: "The words start at 12.5s", **args)
  end

  test "proposing returns the proposal and changes nothing on the entry" do
    response = propose

    assert_not response.error?
    content = response.structured_content
    assert_equal "proposed", content[:outcome]
    proposal = content[:proposal]
    assert_equal({start: 9.1, end: 13.8}, proposal["times_before"])
    assert_equal({start: 12.5, end: 17.25}, proposal["proposed_times"])
    assert_equal({start: 9.1, end: 13.8}, proposal["current_times"])
    assert_equal "pending", proposal["status"]
    assert_match %r{\Ahttp://example.com/transcription_runs/\d+#transcription_candidate_\d+\z}, proposal["review_url"]
    assert_equal 9.1, @entry.reload.region_start.to_f
  end

  test "a refused proposal is a tool error that says why" do
    @entry.update!(accuracy_status: :confirmed)
    response = propose

    assert response.error?
    assert_match(/set_entry_accuracy/, response.content.first[:text])
  end

  test "past the end of the recording is refused" do
    response = propose(start: 58.0, end: 61.0)

    assert response.error?
    assert_match(/past the end of the recording/, response.content.first[:text])
  end

  test "listing shows what became of each proposal, filtered" do
    propose
    candidate = @entry.transcription_candidates.retime.sole
    candidate.dismiss(by: @admin, note: "It starts where it is")

    response = ListRetimeProposalsTool.call(server_context: @context, voice_recording_id: @recording.id)
    assert_not response.error?
    row = response.structured_content[:proposals].sole
    assert_equal ["dismissed", "It starts where it is", @admin.name], row.values_at("status", "review_note", "decided_by")

    assert_empty ListRetimeProposalsTool.call(server_context: @context, status: "pending").structured_content[:proposals]
    assert_equal 1, ListRetimeProposalsTool.call(server_context: @context, entry_id: @entry.id).structured_content[:count]
  end
end
