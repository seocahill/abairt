# frozen_string_literal: true

# Fetch a recording with its diarized segments, dialect region, speakers heard, the full
# transcripts supplied with it, and the entries drawn from it - the surrounding context for
# translating or correcting any one of those entries.
class GetVoiceRecordingTool < ApplicationTool
  tool_name "get_voice_recording"
  title "Get a recording"
  description "Fetch a voice recording by id with its segments, dialect region, speakers and the " \
              "dictionary entries drawn from it. `recording.transcription` (Irish) and " \
              "`recording.transcription_en` (English) are the full transcripts supplied with the " \
              "recording, or null when there are none: consult them before correcting any line."
  input_schema(
    properties: {id: {type: "integer", description: "The voice recording id"}},
    required: ["id"]
  )
  annotations(**READS)

  def self.call(id:, server_context:)
    guard do
      recording = VoiceRecording
        .with_attached_media
        .with_attached_audio_track
        .includes(:users, dictionary_entries: [:speaker, :translator, :tags, {media_attachment: :blob}])
        .find(id)
      params = {host: host(server_context)}

      ok(
        recording: Mcp::VoiceRecordingDetailSerializer.new(recording, params: params).serializable_hash,
        entries: Mcp::EntrySerializer.new(recording.dictionary_entries, params: params).serializable_hash
      )
    end
  end
end
