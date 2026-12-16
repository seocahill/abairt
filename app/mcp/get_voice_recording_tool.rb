# frozen_string_literal: true

# Fetch a recording with its dialect region, speakers heard, the full transcripts supplied with
# it, and the entries drawn from it a page at a time - the surrounding context for translating
# or correcting any one of those entries. The entries are the recording's lines (with ids,
# speaker, times and status), so the raw diarized segments are not repeated.
class GetVoiceRecordingTool < ApplicationTool
  DEFAULT_LIMIT = 100
  MAX_LIMIT = 300

  tool_name "get_voice_recording"
  title "Get a recording"
  description "Fetch a voice recording by id with its dialect region, speakers and the dictionary " \
              "entries drawn from it (its lines), in time order, #{DEFAULT_LIMIT} at a time. To read " \
              "further, call again with `offset` set to `next_offset`; `next_offset` is null on the " \
              "last page. `recording.transcription` (Irish) and `recording.transcription_en` " \
              "(English) are the full transcripts supplied with the recording, or null when there " \
              "are none: consult them before correcting any line."
  input_schema(
    properties: {
      id: {type: "integer", description: "The voice recording id"},
      offset: {type: "integer", description: "How many entries to skip (default 0)"},
      limit: {type: "integer", description: "Entries per page (default #{DEFAULT_LIMIT}, max #{MAX_LIMIT})"}
    },
    required: ["id"]
  )
  annotations(**READS)

  def self.call(id:, server_context:, offset: 0, limit: DEFAULT_LIMIT)
    guard do
      recording = VoiceRecording.with_attached_media.with_attached_audio_track.includes(:users).find(id)
      offset = [offset.to_i, 0].max
      limit = limit.to_i.clamp(1, MAX_LIMIT)
      lines = recording.dictionary_entries.reorder(DictionaryEntry.arel_table[:region_start].asc.nulls_last, :id)
      total = lines.count
      page = lines.includes(:speaker, :translator, :tags, media_attachment: :blob).offset(offset).limit(limit)
      params = {host: host(server_context)}

      ok(
        recording: Mcp::VoiceRecordingDetailSerializer.new(recording, params: params).serializable_hash,
        entries: Mcp::EntrySerializer.new(page, params: params).serializable_hash,
        entries_total: total,
        offset: offset,
        limit: limit,
        next_offset: (offset + limit < total) ? offset + limit : nil
      )
    end
  end
end
