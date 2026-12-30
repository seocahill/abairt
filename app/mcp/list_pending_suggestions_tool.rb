# frozen_string_literal: true

# The assistant's suggestions still waiting for a decision: corrections of
# the Irish, new times and supersessions, oldest first, so a person can go
# through them with the assistant.
class ListPendingSuggestionsTool < ApplicationTool
  KINDS = Mcp::SuggestionSerializer::KINDS

  tool_name "list_pending_suggestions"
  title "List suggestions waiting for a decision"
  description <<~DESC
    List your suggestions still waiting for a decision, oldest first: corrections of a line's Irish (`kind` "text", from save_transcription), new times (`kind` "times", from propose_retime) and lines to supersede (`kind` "supersede", from propose_supersession).

    Each has `suggestion_id`, `entry_id`, what it would change (`text`, `times` or `supersede`), `evidence`, `entry_confirmed` (a confirmed line can't be changed until it is deconfirmed) and `review_url`, the review page where a person can hear and decide it.

    Use it to go through suggestions with the person you are working with; accept one only when they tell you to (accept_suggestion). Filter by `voice_recording_id` or `kind`; `total` is how many are waiting.
  DESC
  input_schema(
    properties: {
      voice_recording_id: {type: "integer", description: "Only suggestions for this recording"},
      kind: {type: "string", enum: KINDS.values, description: "Only this kind of suggestion"},
      limit: {type: "integer", description: "Max results (default 50, max 200)"}
    },
    required: []
  )
  annotations(**READS)

  def self.call(server_context:, voice_recording_id: nil, kind: nil, limit: 50)
    guard do
      scope = TranscriptionCandidate.suggestions.pending
        .includes(:transcription_run, :retained_entry, :resolved_by, :dictionary_entry)
        .order(:created_at, :id)
      scope = scope.where(transcription_run: TranscriptionRun.where(voice_recording_id:)) if voice_recording_id
      scope = scope.where(kind: KINDS.key(kind)) if kind

      suggestions = Mcp::SuggestionSerializer.new(scope.limit(limit.to_i.clamp(1, 200)), params: {host: host(server_context)}).serializable_hash
      ok(total: scope.count, count: suggestions.size, suggestions:)
    end
  end
end
