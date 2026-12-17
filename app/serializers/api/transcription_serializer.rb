# frozen_string_literal: true

# A confirmed transcription. Pass `params: { url_options: { protocol:, host:, port: } }`
# so web_url points at the site that answered.
class Api::TranscriptionSerializer
  include Alba::Resource

  attributes :id, :word_or_phrase, :translation, :region_id, :updated_at

  # Seconds, as numbers: the columns are decimals, which JSON would send as strings.
  attribute(:region_start) { |entry| entry.region_start&.to_f }
  attribute(:region_end) { |entry| entry.region_end&.to_f }

  attribute :audio_url do |entry|
    entry.media_url
  end

  # Where to hear it on abairt.com: the recording at the moment it's said
  # (the moment link from #82), or the entry's own page without a recording.
  attribute :web_url do |entry|
    routes = Rails.application.routes.url_helpers
    if entry.voice_recording_id && entry.region_start
      routes.voice_recording_url(entry.voice_recording_id, t: entry.region_start.to_f, **params[:url_options])
    else
      routes.dictionary_entry_url(entry, **params[:url_options])
    end
  end

  # A placeholder speaker from diarization (a temporary user) is left out.
  attribute :speaker do |entry|
    Api::SpeakerSerializer.new(entry.speaker).serializable_hash unless entry.speaker.nil? || entry.speaker.temporary?
  end

  one :voice_recording, resource: Api::VoiceRecordingSerializer
end
