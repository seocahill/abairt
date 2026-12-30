# frozen_string_literal: true

# Accepts one of the assistant's suggestions on the admin's word, as the
# review page's accept button would: Transcription::AcceptCandidate, with all
# its checks. Recorded as decided by the admin through the assistant.
class AcceptSuggestionTool < ApplicationTool
  NOTES = {
    "differs" => "The line's Irish was replaced; its earlier text is in the line's versions, where it can be restored.",
    "retime" => "The new times and a new clip are on the line; Undo on the review page puts the earlier ones back.",
    "supersede" => "The line is superseded and no longer shown; Undo on the review page brings it back."
  }.freeze

  tool_name "accept_suggestion"
  title "Accept a suggestion"
  description <<~DESC
    Accept one suggestion (by `suggestion_id` from list_pending_suggestions) on behalf of the person you are working with, as the review page's accept button would. Only call this when they have told you, in this conversation, to accept that particular suggestion. Never accept a suggestion on your own judgment (yours or anyone else's), never several on one instruction like "accept them all", and never to get your own proposal applied: each is a person's decision, and the review page (`review_url`) is where they can hear it first.

    For a "text" suggestion pass `current_text`: the line's Irish exactly as list_pending_suggestions showed it (`text.current`), so a correction made meanwhile is never overwritten. New times and supersessions check themselves that the line hasn't changed since they were proposed.

    It is recorded as accepted by the person, through the assistant (`decided_through` "assistant"). Text changes can be restored from the line's versions; new times and supersessions can be undone on the review page.

    Errors (nothing changes): no such suggestion; already decided; a confirmed line (deconfirm it first with set_entry_accuracy, if the person says so); a line changed since it was read or proposed; `current_text` missing for a text suggestion; a new clip that couldn't be cut.
  DESC
  input_schema(
    properties: {
      suggestion_id: {type: "integer", description: "The suggestion to accept, from list_pending_suggestions"},
      current_text: {type: "string", description: "For a text suggestion: the line's Irish as you last read it (text.current)"}
    },
    required: ["suggestion_id"]
  )
  annotations(**WRITES)

  def self.call(suggestion_id:, server_context:, current_text: nil)
    guard do
      user = current_user(server_context)
      candidate = TranscriptionCandidate.suggestions.includes(:transcription_run, :dictionary_entry).find(suggestion_id)
      authorize!(user, candidate, :update?)
      return error("Pass current_text: the line's Irish as you last read it, so a correction made since isn't overwritten.") if candidate.differs? && current_text.nil?

      service = Transcription::AcceptCandidate.new(candidate, by: user, current_text:, via: TranscriptionCandidate::VIA_ASSISTANT)
      return error(service.error) unless as_assistant(user) { service.call }

      suggestion = Mcp::SuggestionSerializer.new(candidate.reload, params: {host: host(server_context)}).serializable_hash
      ok(outcome: "accepted", suggestion:, note: NOTES.fetch(candidate.kind, ""))
    end
  end
end
