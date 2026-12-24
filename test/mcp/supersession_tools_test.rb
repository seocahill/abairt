require "test_helper"

class SupersessionToolsTest < ActiveSupport::TestCase
  include RepeatedLines

  setup do
    @admin = users(:admin)
    @context = {user: @admin, host: "example.com"}
    build_repeated_lines
  end

  # As the tool receives it from a client: the lines as get_dictionary_entry showed them.
  def propose(**args)
    ProposeSupersessionTool.call(server_context: @context, duplicate_id: @repeat.id, retained_id: @kept.id,
      expected_duplicate: as_read(@repeat).symbolize_keys, expected_retained: as_read(@kept).symbolize_keys,
      evidence: "Repeats the earlier line where another is spoken", **args)
  end

  test "proposing returns the proposal and changes nothing on either line" do
    before = [@repeat.reload.updated_at, @kept.reload.updated_at]
    response = propose

    assert_not response.error?, response.content.inspect
    content = response.structured_content
    assert_equal "proposed", content[:outcome]
    proposal = content[:proposal]
    assert_equal [@repeat.id, @kept.id, @recording.id, "pending"], proposal.values_at("duplicate_entry_id", "retained_entry_id", "voice_recording_id", "status")
    assert_equal "146.73", proposal["duplicate_as_proposed"]["region_start"]
    assert_nil proposal["duplicate_now"]["superseded_by_id"]
    assert_match %r{\Ahttp://example.com/transcription_runs/\d+#transcription_candidate_\d+\z}, proposal["review_url"]
    assert_equal before, [@repeat.reload.updated_at, @kept.reload.updated_at]
    assert_not @repeat.superseded?
  end

  test "a refused proposal is a tool error that says why" do
    @repeat.update!(accuracy_status: :confirmed)
    response = propose(expected_duplicate: as_read(@repeat))

    assert response.error?
    assert_match(/set_entry_accuracy/, response.content.first[:text])
  end

  test "a line read before it changed is refused" do
    response = propose(expected_retained: as_read(@kept).merge("translation" => "an older translation"))

    assert response.error?
    assert_match(/translation of line #{@kept.id} changed/, response.content.first[:text])
  end

  test "listing shows what became of each proposal, filtered by either line" do
    propose
    candidate = @repeat.transcription_candidates.supersede.sole
    Transcription::AcceptSupersession.call(candidate, by: @admin)

    response = ListSupersessionProposalsTool.call(server_context: @context, voice_recording_id: @recording.id)
    assert_not response.error?
    row = response.structured_content[:proposals].sole
    assert_equal ["accepted", @admin.name], row.values_at("status", "decided_by")
    assert_equal @kept.id, row["duplicate_now"]["superseded_by_id"]

    assert_equal 1, ListSupersessionProposalsTool.call(server_context: @context, entry_id: @kept.id).structured_content[:count]
    assert_empty ListSupersessionProposalsTool.call(server_context: @context, status: "pending").structured_content[:proposals]
  end

  test "entries say which line they are superseded by" do
    Transcription::AcceptSupersession.call(proposed_supersession, by: @admin)

    entries = GetVoiceRecordingTool.call(server_context: @context, id: @recording.id).structured_content[:entries]
    assert_equal @kept.id, entries.find { |entry| entry["id"] == @repeat.id }["superseded_by"]
    assert_nil entries.find { |entry| entry["id"] == @kept.id }["superseded_by"]
  end
end
