# frozen_string_literal: true

# Fetch a single entry in full detail: translation, dialect/speaker context, the recording it
# came from (summarised), the lines either side of it in that recording, and its
# translation/accuracy history.
class GetDictionaryEntryTool < ApplicationTool
  LINES_AROUND = 3

  tool_name "get_dictionary_entry"
  title "Get a dictionary entry"
  description "Fetch a single abairt dictionary entry by id in full detail: translation, dialect, " \
              "speaker, tags, notes, audio, the source recording (summarised), `lines_around` (up to " \
              "#{LINES_AROUND} lines before and after it in that recording, in time order) and its " \
              "edit history. For more of the recording, page through get_voice_recording."
  input_schema(
    properties: {id: {type: "integer", description: "The dictionary entry id"}},
    required: ["id"]
  )
  annotations(**READS)

  def self.call(id:, server_context:)
    guard do
      entry = DictionaryEntry
        .includes(
          :speaker, :translator, :tags, :versions, {entry_notes: :user},
          {media_attachment: :blob},
          {voice_recording: [:users, {media_attachment: :blob}, {audio_track_attachment: :blob}]}
        )
        .find(id)

      detail = Mcp::EntryDetailSerializer.new(entry, params: {host: host(server_context)}).serializable_hash
      ok(detail.merge(lines_around: lines_around(entry)))
    end
  end

  # The timed lines either side of the entry in its own recording; none without a recording.
  def self.lines_around(entry)
    return [] if entry.voice_recording_id.nil?

    ids = LineContext.new([entry.voice_recording_id]).neighbour_ids(entry, lines: LINES_AROUND)
    lines = DictionaryEntry.includes(:speaker).where(id: ids).order(:region_start, :id)
    Mcp::LineSerializer.new(lines).serializable_hash
  end
end
