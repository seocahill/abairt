# frozen_string_literal: true

# The repeated lines the assistant proposed superseding (propose_supersession)
# and what became of each: waiting, accepted, dismissed with the reviewer's
# reason, or undone.
class ListSupersessionProposalsTool < ApplicationTool
  tool_name "list_supersession_proposals"
  title "List proposed supersessions"
  description <<~DESC
    List the repeated lines you proposed superseding with propose_supersession, newest first, and what became of each: `status` is "pending" (waiting for an admin), "accepted" (the duplicate is superseded and not shown), "dismissed" (the admin kept both; `review_note` says why when given) or "reverted" (accepted, then undone).

    Each has both lines as proposed and as they are now (`duplicate_as_proposed`, `duplicate_now`, `retained_as_proposed`, `retained_now`), `evidence` and `review_url`. Read these before proposing more for a recording, and don't propose again what was dismissed or undone unless you have new evidence.

    Filter by `voice_recording_id`, `entry_id` (either line) or `status`.
  DESC
  input_schema(
    properties: {
      voice_recording_id: {type: "integer", description: "Only lines from this recording"},
      entry_id: {type: "integer", description: "Only proposals involving this entry, as duplicate or retained"},
      status: {type: "string", enum: TranscriptionCandidate.statuses.keys, description: "Only proposals in this state"},
      limit: {type: "integer", description: "Max results (default 50, max 200)"}
    },
    required: []
  )
  annotations(**READS)

  def self.call(server_context:, voice_recording_id: nil, entry_id: nil, status: nil, limit: 50)
    guard do
      scope = TranscriptionCandidate.supersede
        .includes(:transcription_run, :resolved_by, :reverted_by, dictionary_entry: {media_attachment: :blob}, retained_entry: {media_attachment: :blob})
        .order(created_at: :desc, id: :desc)
      scope = scope.where(transcription_run: TranscriptionRun.where(voice_recording_id:)) if voice_recording_id
      scope = scope.where(dictionary_entry_id: entry_id).or(scope.where(retained_entry_id: entry_id)) if entry_id
      scope = scope.where(status:) if status

      proposals = Mcp::SupersessionProposalSerializer.new(scope.limit(limit.to_i.clamp(1, 200)), params: {host: host(server_context)}).serializable_hash
      ok(count: proposals.size, proposals:)
    end
  end
end
