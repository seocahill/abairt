# frozen_string_literal: true

# The assistant's Irish corrections that a person reviewed and kept the current
# line over, with their reason when given, newest first: what to learn from
# before suggesting more.
class ListRejectedSuggestionsTool < ApplicationTool
  tool_name "list_rejected_suggestions"
  title "List rejected suggestions"
  description <<~DESC
    List your Irish corrections (from save_transcription, outcome "suggested") that a person reviewed and rejected, keeping the current line. Newest first.

    Each has `suggested` (your correction), `current` (what the line reads now), and `reason`: the reviewer's note on why, when they gave one. Read these before working through a recording, and don't suggest a rejected correction again unless you have new evidence; learn from the reasons for similar lines elsewhere.

    Filter by `voice_recording_id`, by `since` (an ISO 8601 date or time), or set `with_reason: true` for only those with a note.
  DESC
  input_schema(
    properties: {
      voice_recording_id: {type: "integer", description: "Only lines from this recording"},
      since: {type: "string", description: "Only those rejected at or after this ISO 8601 date or time"},
      with_reason: {type: "boolean", description: "Only those the reviewer gave a reason for"},
      limit: {type: "integer", description: "Max results (default 50, max 200)"}
    },
    required: []
  )
  annotations(**READS)

  def self.call(server_context:, voice_recording_id: nil, since: nil, with_reason: false, limit: 50)
    from = since.presence && parse_time(since)
    return error("`since` must be an ISO 8601 date or time, e.g. 2026-12-01.") if since.present? && from.nil?

    guard do
      scope = TranscriptionCandidate.rejected_suggestions.includes(:transcription_run, :dictionary_entry, :resolved_by)
      scope = scope.where(transcription_run: TranscriptionRun.where(voice_recording_id:)) if voice_recording_id
      scope = scope.where(resolved_at: from..) if from
      scope = scope.where.not(review_note: nil) if with_reason

      suggestions = Mcp::RejectedSuggestionSerializer.new(scope.limit(limit.to_i.clamp(1, 200))).serializable_hash
      ok(count: suggestions.size, suggestions:)
    end
  end

  def self.parse_time(value)
    Time.zone.iso8601(value)
  rescue ArgumentError
    nil
  end
  private_class_method :parse_time
end
