# frozen_string_literal: true

# Accepts the assistant's suggestions on the admin's word, one or a batch, as
# the review page's accept button would: Transcription::AcceptCandidate, with
# all its checks, for each one on its own. Recorded as decided by the admin
# through the assistant.
class AcceptSuggestionTool < ApplicationTool
  # Each set of new times cuts a clip, so a batch is kept short.
  MAX_BATCH = 25

  NOTES = {
    "differs" => "The line's Irish was replaced; its earlier text is in the line's versions, where it can be restored.",
    "retime" => "The new times and a new clip are on the line; Undo on the review page puts the earlier ones back.",
    "supersede" => "The line is superseded and no longer shown; Undo on the review page brings it back."
  }.freeze

  NEEDS_TEXT = "Pass current_text: the line's Irish as you last read it, so a correction made since isn't overwritten."

  tool_name "accept_suggestion"
  title "Accept suggestions"
  description <<~DESC
    Accept suggestions (by `suggestion_id` from list_pending_suggestions) on behalf of the person you are working with, as the review page's accept button would: one with `suggestion_id`, or a batch of up to #{MAX_BATCH} with `suggestions`. Only accept what they have told you, in this conversation, to accept: particular suggestions, or a set they named (for example "the times you just listed for recording 120"). Never accept a suggestion on your own judgment (yours or anyone else's), never more than they named, and never to get your own proposal applied: each is a person's decision, and the review page (`review_url`) is where they can hear it first.

    For a "text" suggestion pass `current_text`: the line's Irish exactly as list_pending_suggestions showed it (`text.current`), so a correction made meanwhile is never overwritten. New times and supersessions check themselves that the line hasn't changed since they were proposed.

    In a batch each suggestion is accepted on its own, in the order given, with every check: one that is refused doesn't stop the others. The answer gives each one's `outcome` ("accepted", or "refused" with the `reason`) and how many of each; tell the person which were refused and why. Later ones see what earlier ones changed, so a batch with two suggestions for the same line accepts the first and refuses the second.

    It is recorded as accepted by the person, through the assistant (`decided_through` "assistant"). Text changes can be restored from the line's versions; new times and supersessions can be undone on the review page.

    Refused (nothing changes for that suggestion): no such suggestion; already decided; a confirmed line (deconfirm it first with set_entry_accuracy, if the person says so); a line changed since it was read or proposed; `current_text` missing for a text suggestion; a new clip that couldn't be cut. Give either `suggestion_id` or `suggestions`, not both; a batch over #{MAX_BATCH} is refused whole.
  DESC
  input_schema(
    properties: {
      suggestion_id: {type: "integer", description: "One suggestion to accept, from list_pending_suggestions"},
      current_text: {type: "string", description: "With suggestion_id, for a text suggestion: the line's Irish as you last read it (text.current)"},
      suggestions: {
        type: "array",
        maxItems: MAX_BATCH,
        description: "A batch to accept, in order, each on its own",
        items: {
          type: "object",
          properties: {
            suggestion_id: {type: "integer"},
            current_text: {type: "string", description: "For a text suggestion: the line's Irish as you last read it"}
          },
          required: ["suggestion_id"]
        }
      }
    },
    required: []
  )
  annotations(**WRITES)

  def self.call(server_context:, suggestion_id: nil, current_text: nil, suggestions: nil)
    return error("Give either suggestion_id or suggestions, not both.") if suggestion_id && suggestions
    return batch(server_context, suggestions) if suggestions
    return error("Give suggestion_id, or suggestions for a batch.") unless suggestion_id

    guard do
      candidate = accept(server_context, suggestion_id, current_text)
      ok(outcome: "accepted", suggestion: serialize(candidate, server_context), note: NOTES.fetch(candidate.kind, ""))
    rescue Refused => e
      error(e.message)
    end
  end

  class Refused < StandardError; end

  class << self
    private

    def batch(server_context, suggestions)
      items = Array(suggestions).map { |item| item.to_h.symbolize_keys }
      return error("Give at least one suggestion.") if items.empty?
      return error("At most #{MAX_BATCH} suggestions at a time; nothing was accepted.") if items.size > MAX_BATCH
      return error("Each suggestion needs a suggestion_id; nothing was accepted.") if items.any? { |item| item[:suggestion_id].blank? }

      results = items.map { |item| batch_result(server_context, item) }
      accepted = results.select { |result| result[:outcome] == "accepted" }
      ok(accepted: accepted.size, refused: results.size - accepted.size, results:,
        notes: accepted.map { |result| NOTES[result[:kind]] }.uniq.compact)
    end

    def batch_result(server_context, item)
      candidate = accept(server_context, item[:suggestion_id], item[:current_text])
      suggestion = serialize(candidate, server_context)
      {suggestion_id: candidate.id, outcome: "accepted", kind: candidate.kind, suggestion:}
    rescue Refused => e
      {suggestion_id: item[:suggestion_id], outcome: "refused", reason: e.message}
    rescue ActiveRecord::RecordNotFound
      {suggestion_id: item[:suggestion_id], outcome: "refused", reason: "No suggestion with that id."}
    rescue Pundit::NotAuthorizedError
      {suggestion_id: item[:suggestion_id], outcome: "refused", reason: "You are not authorized to perform that action."}
    end

    # Accepts one suggestion, or raises Refused (or RecordNotFound,
    # NotAuthorizedError) with nothing changed for it.
    def accept(server_context, suggestion_id, current_text)
      user = current_user(server_context)
      candidate = TranscriptionCandidate.suggestions.includes(:transcription_run, :dictionary_entry).find(suggestion_id)
      authorize!(user, candidate, :update?)
      raise Refused, NEEDS_TEXT if candidate.differs? && current_text.nil?

      service = Transcription::AcceptCandidate.new(candidate, by: user, current_text:, via: TranscriptionCandidate::VIA_ASSISTANT)
      raise Refused, service.error unless as_assistant(user) { service.call }

      candidate.reload
    end

    def serialize(candidate, server_context)
      Mcp::SuggestionSerializer.new(candidate, params: {host: host(server_context)}).serializable_hash
    end
  end
end
