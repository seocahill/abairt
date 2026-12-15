# frozen_string_literal: true

# Add a note to an entry without touching anything else: the Irish, English and
# confirmation stay as they are, and earlier notes are kept. Works on confirmed
# entries too. Each note is its own row with who added it and when.
class AppendEntryNoteTool < ApplicationTool
  tool_name "append_entry_note"
  title "Add a note to an entry"
  description "Add a note to a dictionary entry. Earlier notes are kept, and the transcription, " \
              "English and confirmation status are not changed, so it works on confirmed entries. " \
              "Each note records who added it and when."
  input_schema(
    properties: {
      id: {type: "integer", description: "The dictionary entry id"},
      note: {type: "string", description: "The note to add (up to #{EntryNote::MAX_LENGTH} characters)"}
    },
    required: ["id", "note"]
  )
  annotations(**WRITES, idempotent_hint: false)

  def self.call(id:, note:, server_context:)
    guard do
      entry = DictionaryEntry.find(id)
      user = current_user(server_context)
      authorize!(user, entry, :add_note?)

      added = entry.entry_notes.create!(user: user, body: note.to_s.strip, via: Transcription::CorrectAsr::VIA)
      ok(id: entry.id, added_note_id: added.id,
        entry_notes: Mcp::EntryNoteSerializer.new(entry.entry_notes.includes(:user)).serializable_hash)
    end
  end
end
