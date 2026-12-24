# frozen_string_literal: true

# The new times the assistant proposed (propose_retime) and what became of
# each: waiting, used, dismissed with the reviewer's reason, or undone.
class ListRetimeProposalsTool < ApplicationTool
  tool_name "list_retime_proposals"
  title "List proposed new times"
  description <<~DESC
    List the new times you proposed with propose_retime, newest first, and what became of each: `status` is "pending" (waiting for an admin), "accepted" (in use), "dismissed" (the admin kept the times it had; `review_note` says why when given) or "reverted" (used, then undone).

    Each has `times_before` (what the line had when proposed), `proposed_times`, `current_times` (what it has now), `evidence` and `review_url`. Read these before proposing more for a recording, and don't propose again what was dismissed or undone unless you have new evidence.

    Filter by `voice_recording_id`, `entry_id` or `status`.
  DESC
  input_schema(
    properties: {
      voice_recording_id: {type: "integer", description: "Only lines from this recording"},
      entry_id: {type: "integer", description: "Only this dictionary entry"},
      status: {type: "string", enum: TranscriptionCandidate.statuses.keys, description: "Only proposals in this state"},
      limit: {type: "integer", description: "Max results (default 50, max 200)"}
    },
    required: []
  )
  annotations(**READS)

  def self.call(server_context:, voice_recording_id: nil, entry_id: nil, status: nil, limit: 50)
    guard do
      scope = TranscriptionCandidate.retime.includes(:transcription_run, :dictionary_entry, :resolved_by, :reverted_by)
        .order(created_at: :desc, id: :desc)
      scope = scope.where(transcription_run: TranscriptionRun.where(voice_recording_id:)) if voice_recording_id
      scope = scope.where(dictionary_entry_id: entry_id) if entry_id
      scope = scope.where(status:) if status

      proposals = Mcp::RetimeProposalSerializer.new(scope.limit(limit.to_i.clamp(1, 200)), params: {host: host(server_context)}).serializable_hash
      ok(count: proposals.size, proposals:)
    end
  end
end
