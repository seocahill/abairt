# frozen_string_literal: true

# The assistant's correction of an entry's Irish. It is always kept: saved on the entry when the
# line is still untouched machine ASR, otherwise put up for a person to review, so the assistant
# never overwrites anyone's work. Transcription::CorrectAsr makes the call (and authorizes each
# outcome with Pundit); this tool only delegates and reports.
class SaveTranscriptionTool < ApplicationTool
  APPLIED_NOTE = "Only the Irish was changed. The English translation, the confirmation status " \
                 "and the original ASR were left as they were, so the translation was written for " \
                 "the old Irish and may need review."
  SUGGESTED_NOTE = "Nothing on the entry was changed. The correction waits on the review page for " \
                   "a person to use or dismiss; if used, the English translation may need review."

  tool_name "save_transcription"
  title "Correct an entry's Irish"
  description <<~DESC
    Correct the Irish (word_or_phrase) of a dictionary entry from a recording. Always make your correction: it is never lost, and it is kept in one of two ways.

    - outcome "applied": the line is still untouched machine ASR and its Irish is exactly `expected_text`, so the correction is saved on the entry. The edit is versioned, marked as the assistant's, and reversible.
    - outcome "suggested": anything else (a person may have checked or edited the line, it is or was confirmed, its machine origin can't be shown, or it changed since you read it). The entry is not changed. The correction waits on the review page (`review_url`) for an admin to use or dismiss, and `reason` says why it wasn't applied. This is a success, not a failure: don't retry it, and don't deconfirm or change the entry to get it applied.

    How to work through a recording: first call list_rejected_suggestions (with its voice_recording_id, and without it for recent ones elsewhere) to see the corrections a person rejected and why, and don't suggest those again. Then read it with get_voice_recording and consult its full transcripts (`recording.transcription`, `recording.transcription_en`) and audio. Then call this once for each line you would change, passing that entry's word_or_phrase exactly as returned as `expected_text`. Skip lines that are already right. Calling again for a line whose suggestion is still waiting replaces that suggestion.

    Only the Irish changes: the English translation, the confirmation status and the original ASR are left as they were, so the translation may need review.

    Errors (nothing is saved or queued): a blank correction; one identical to the current Irish; an entry with no recording (legacy entries are always skipped); a line with no times in its recording; a line whose earlier suggestion was already used or dismissed in the review that is still open.
  DESC
  input_schema(
    properties: {
      id: {type: "integer", description: "The dictionary entry id"},
      expected_text: {type: "string", description: "The entry's word_or_phrase exactly as you last read it (from get_voice_recording or get_dictionary_entry)"},
      word_or_phrase: {type: "string", description: "The corrected Irish"}
    },
    required: ["id", "expected_text", "word_or_phrase"]
  )
  annotations(**WRITES, idempotent_hint: true)

  def self.call(id:, expected_text:, word_or_phrase:, server_context:)
    guard do
      service = Transcription::CorrectAsr.new(DictionaryEntry.find(id), by: current_user(server_context),
        expected_text: expected_text, replacement: word_or_phrase)
      return error(service.error) unless service.call

      ok((service.outcome == :applied) ? applied(service, server_context) : suggested(service, server_context))
    end
  end

  def self.applied(service, server_context)
    {
      outcome: "applied",
      entry: Mcp::EntryDetailSerializer.new(service.entry, params: {host: host(server_context)}).serializable_hash,
      previous_word_or_phrase: service.previous_text,
      version_id: service.version.id,
      translation_may_need_review: true,
      note: APPLIED_NOTE
    }
  end

  def self.suggested(service, server_context)
    candidate = service.candidate
    {
      outcome: "suggested",
      reason: service.reason,
      entry_id: service.entry.id,
      current_word_or_phrase: service.entry.word_or_phrase,
      suggested_word_or_phrase: candidate.word_or_phrase,
      suggestion_id: candidate.id,
      review_url: Rails.application.routes.url_helpers.transcription_run_url(candidate.transcription_run_id, host: host(server_context), port: nil),
      note: SUGGESTED_NOTE
    }
  end
end
