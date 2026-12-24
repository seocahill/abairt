# frozen_string_literal: true

# A line that repeats another line of the same recording, proposed for
# superseding by it. It is only ever a proposal: Transcription::ProposeSupersession
# puts it up for an admin to accept or dismiss, and nothing on either line
# changes until they do.
class ProposeSupersessionTool < ApplicationTool
  NOTE = "Nothing on either line was changed. The proposal waits on the review page for an admin to accept " \
         "or dismiss; if accepted, the duplicate is kept whole but no longer shown, and it can be undone there."

  LINE = {
    type: "object",
    description: "The line exactly as get_dictionary_entry gave it",
    properties: {
      word_or_phrase: {type: "string"},
      translation: {type: ["string", "null"]},
      region_start: {type: ["number", "string"]},
      region_end: {type: ["number", "string"]},
      updated_at: {type: "string", description: "ISO 8601, as read"}
    },
    required: Transcription::LineSnapshot::EXPECTED
  }.freeze

  tool_name "propose_supersession"
  title "Propose superseding a repeated line"
  description <<~DESC
    Propose that a dictionary entry which repeats another line of the same recording (`duplicate_id`) be superseded by that line (`retained_id`). Nothing changes: the proposal waits on the review page (`review_url`) for an admin, who listens to both and accepts or dismisses it. If accepted, the duplicate is kept whole (text, translation, clip, notes, credit, history, id) but is no longer shown in the read-along, captions, search, counts or training data; it can be undone there. Never retry a proposal to get it applied.

    Only for a real repeat: the same words placed a second time where they are not spoken. Lines whose times overlap are not repeats on their own (two people can speak at once), and a line that is merely wrong should be corrected instead. Keep the line that is spoken where it is placed, usually the earlier or credited one; never propose superseding a line by an unrelated line that happens to be at the same time. Call list_supersession_proposals for the recording first, and don't propose again what a person dismissed (read their `review_note`) unless you have new evidence.

    Pass both lines' `word_or_phrase`, `translation`, `region_start`, `region_end` and `updated_at` exactly as get_dictionary_entry gave them, as `expected_duplicate` and `expected_retained`.

    A confirmed duplicate is refused: deconfirm it first with set_entry_accuracy (status "unconfirmed") if it really is a repeat. A credited duplicate is allowed; the reviewer is warned. Calling again for a line whose proposal is still waiting replaces that proposal.

    Errors (nothing is proposed): no evidence; the same line twice; lines of different recordings; a duplicate with no times, already superseded, or that other lines are superseded by; a retained line that is itself superseded; a confirmed duplicate; either line changed since you read it (read it again); a proposal for this line already decided in the review that is still open.
  DESC
  input_schema(
    properties: {
      duplicate_id: {type: "integer", description: "The entry that repeats the other and would no longer be shown"},
      retained_id: {type: "integer", description: "The entry kept in its place (same recording)"},
      expected_duplicate: LINE,
      expected_retained: LINE,
      evidence: {type: "string", description: "Why it is a repeat: what you heard or read, and where. Overlapping times are not enough. Shown to the reviewer."}
    },
    required: ["duplicate_id", "retained_id", "expected_duplicate", "expected_retained", "evidence"]
  )
  annotations(**WRITES, idempotent_hint: true)

  def self.call(duplicate_id:, retained_id:, expected_duplicate:, expected_retained:, evidence:, server_context:)
    guard do
      service = Transcription::ProposeSupersession.new(DictionaryEntry.find(duplicate_id), retained: DictionaryEntry.find(retained_id),
        by: current_user(server_context), expected: expected_duplicate, expected_retained:, evidence:)
      return error(service.error) unless service.call

      proposal = Mcp::SupersessionProposalSerializer.new(service.candidate, params: {host: host(server_context)}).serializable_hash
      ok(outcome: "proposed", proposal:, note: NOTE)
    end
  end
end
