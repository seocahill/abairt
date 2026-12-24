# frozen_string_literal: true

# A recording to pick from, without its transcript: fetch that with
# `GET /api/voice_recordings/:id` when it is played.
class Api::RecordingSummarySerializer
  include Alba::Resource

  attributes :id, :title, :duration_seconds

  attribute :dialect_region, &:dialect_region
  # Lines superseded by another (they repeat it) aren't in the transcript.
  # Pass `params: {superseded_counts: {recording_id => count}}` to leave them out.
  attribute :lines_count do |recording|
    recording.dictionary_entries_count - params.fetch(:superseded_counts, {}).fetch(recording.id, 0)
  end

  attribute :audio_url do |recording|
    Rails.application.routes.url_helpers.url_for(recording.listening_audio)
  end

  # The recording's page on abairt.com. Needs `params: { url_options: { protocol:, host:, port: } }`.
  attribute :web_url do |recording|
    Rails.application.routes.url_helpers.voice_recording_url(recording, **params[:url_options])
  end
end
