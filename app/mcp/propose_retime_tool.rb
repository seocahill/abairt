# frozen_string_literal: true

# The assistant's new times for a line whose subtitle is in the wrong place.
# It is only ever a proposal: Transcription::ProposeRetime puts it up for an
# admin to use or dismiss, and nothing on the entry changes until they do.
class ProposeRetimeTool < ApplicationTool
  NOTE = "Nothing on the entry was changed. The new times wait on the review page for an admin to use " \
         "or dismiss; if used, a new clip is cut for them and the change can be undone there."

  tool_name "propose_retime"
  title "Propose new times for a line"
  description <<~DESC
    Propose new start and end times (in seconds from the start of the recording) for a dictionary entry whose times don't match where its words are spoken. Nothing on the entry changes: the proposal waits on the review page (`review_url`) for an admin, who listens to both and uses or dismisses it. Using it cuts a new clip for the new times and publishes the times and the clip together; it can be undone there. Never retry a proposal to get it applied.

    How to work through a recording: call list_retime_proposals for it first, and don't propose again what a person dismissed (read their `review_note`) unless you have new evidence. Read the recording with get_voice_recording and its lines' times, and listen or compare transcripts (rerun_abair_asr on a short clip helps). Propose only lines that are wrong: within one recording some lines are often right while others are off by different amounts, so never shift a whole recording by one offset, and never take machine timestamps as proof on their own. Pass the line's start and end exactly as you read them as `expected_start` and `expected_end`.

    A line that repeats another line of the recording isn't retimed: propose superseding it with propose_supersession. Lines that should be split or merged can't be fixed here: say so with append_entry_note on the line instead.

    A confirmed line is refused: deconfirm it first with set_entry_accuracy (status "unconfirmed"), then propose; once the new times are used, it can be confirmed again with set_entry_accuracy. Calling again for a line whose proposal is still waiting replaces that proposal.

    Errors (nothing is proposed): times that aren't numbers, are negative, end before they start or run past the end of the recording; a recording whose length is unknown; no evidence; times the same as the current ones; an entry with no recording or no times; a confirmed entry; `expected_start`/`expected_end` that aren't the entry's times any more (read it again); new times for this line already decided in the review that is still open.
  DESC
  input_schema(
    properties: {
      id: {type: "integer", description: "The dictionary entry id"},
      expected_start: {type: "number", description: "The entry's region_start exactly as you last read it"},
      expected_end: {type: "number", description: "The entry's region_end exactly as you last read it"},
      start: {type: "number", description: "The proposed start, in seconds from the start of the recording"},
      end: {type: "number", description: "The proposed end, in seconds from the start of the recording"},
      evidence: {type: "string", description: "Why the current times are wrong and the new ones right: what you heard or read, and where. Shown to the reviewer."}
    },
    required: ["id", "expected_start", "expected_end", "start", "end", "evidence"]
  )
  annotations(**WRITES, idempotent_hint: true)

  def self.call(id:, expected_start:, expected_end:, start:, server_context:, evidence:, **times)
    guard do
      service = Transcription::ProposeRetime.new(DictionaryEntry.find(id), by: current_user(server_context),
        expected_start:, expected_end:, region_start: start, region_end: times[:end], evidence:)
      return error(service.error) unless service.call

      proposal = Mcp::RetimeProposalSerializer.new(service.candidate, params: {host: host(server_context)}).serializable_hash
      ok(outcome: "proposed", proposal:, note: NOTE)
    end
  end
end
