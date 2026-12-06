# frozen_string_literal: true

# A single recording as get_voice_recording returns it: everything in Mcp::VoiceRecordingSerializer
# plus the full transcripts supplied with the recording (Irish and English), which the assistant
# should consult before correcting any of its lines. Null when the recording has none.
#
# Kept out of the base serializer on purpose: the full text is long, so recording lists and the
# recording nested in an entry's detail carry only the summary.
class Mcp::VoiceRecordingDetailSerializer < Mcp::VoiceRecordingSerializer
  attribute :transcription do |recording|
    recording.transcription.presence
  end

  attribute :transcription_en do |recording|
    recording.transcription_en.presence
  end
end
