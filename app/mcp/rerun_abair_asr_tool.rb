# frozen_string_literal: true

# Re-run abair.ie's current recogniser over a short stretch of a recording and return what it
# hears, to compare with the transcript held for it. Read-only: nothing is saved, no entry
# changes. Abairt cuts the clip and calls abair.ie with its own key. See Asr::ClipRecognition.
class RerunAbairAsrTool < ApplicationTool
  tool_name "rerun_abair_asr"
  title "Re-run abair.ie on a clip"
  description "Run abair.ie's current speech recogniser over a short clip of a recording (up to " \
              "#{Asr::ClipRecognition::MAX_SECONDS} seconds) and return the raw Irish it hears. " \
              "Read-only: nothing is saved and no entry changes. The recogniser returns no word " \
              "timings or model version, so the only timestamps are the clip's own start and end " \
              "in the recording. Each call uses abair.ie quota; keep it to disputed passages."
  input_schema(
    properties: {
      recording_id: {type: "integer", description: "The voice recording id"},
      start_seconds: {type: "number", description: "Where the clip starts, in seconds from the start of the recording"},
      end_seconds: {type: "number", description: "Where the clip ends, in seconds from the start of the recording"}
    },
    required: ["recording_id", "start_seconds", "end_seconds"]
  )
  # Changes nothing here, but calls abair.ie, outside abairt.
  annotations(**READS, open_world_hint: true)

  def self.call(recording_id:, start_seconds:, end_seconds:, server_context:)
    guard do
      recording = VoiceRecording.with_attached_audio_track.with_attached_media.find(recording_id)
      ok(Asr::ClipRecognition.new(recording, start_seconds:, end_seconds:).call)
    rescue Asr::ClipRecognition::Error => e
      error(e.message)
    end
  end
end
