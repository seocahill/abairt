# frozen_string_literal: true

# Recording context: the source audio an entry was drawn from, its dialect region and the
# speakers heard in it. Segments are summarised as counts, never dumped: a long recording's
# segments run to 150 KB, and this serializer is nested in every entry the MCP returns. The
# lines themselves come from get_voice_recording's paged entries.
#
# Pass `params: { host: ... }` so the URLs can be built without a request context. A list can
# also pass `checked_counts: { recording_id => count }` (see .checked_counts) to count the
# checked entries of every recording in one query.
class Mcp::VoiceRecordingSerializer
  include Alba::Resource

  # Signed Active Storage URL for an attachment, or nil when nothing is attached.
  def self.blob_url(attachment, host)
    return nil unless attachment.attached?

    Rails.application.routes.url_helpers.rails_blob_url(attachment, host: host)
  rescue
    nil
  end

  # Confirmed entries per recording, in one query.
  def self.checked_counts(recordings)
    DictionaryEntry.confirmed_accuracy.where(voice_recording_id: recordings.map(&:id)).group(:voice_recording_id).count
  end

  attributes :id, :title, :description

  attribute :external_id, &:fotheidil_video_id
  attribute :duration_seconds, &:duration_seconds
  attribute :dialect_region, &:dialect_region

  # The original uploaded recording (video or audio).
  attribute :media_url do |recording|
    Mcp::VoiceRecordingSerializer.blob_url(recording.media, params[:host])
  end

  # The extracted/downsampled audio track used for transcription.
  attribute :audio_track_url do |recording|
    Mcp::VoiceRecordingSerializer.blob_url(recording.audio_track, params[:host])
  end

  attribute :entries_count do |recording|
    recording.dictionary_entries_count
  end

  attribute :segments_count, &:segments_count

  attribute :checked_count do |recording|
    counts = params[:checked_counts] || Mcp::VoiceRecordingSerializer.checked_counts([recording])
    counts.fetch(recording.id, 0)
  end

  # The recording's page on abairt.com.
  attribute :url do |recording|
    Rails.application.routes.url_helpers.voice_recording_url(recording, host: params[:host])
  end

  many :users, resource: Mcp::SpeakerSerializer, key: :speakers
end
