# frozen_string_literal: true

# Job to process Fotheidil videos using the ProcessVideoOperation
class ProcessFotheidilVideoJob < ApplicationJob
  queue_as :default

  # One Fotheidil job at a time, shared with TranscriptionRerunJob so the two
  # don't pile onto Abair together. Processing can take over 30 minutes, so
  # hold the slot long enough to cover it.
  limits_concurrency to: 1, key: "fotheidil_browser", group: "fotheidil", duration: 1.hour

  # A network error or rate limit is retried (see ApplicationJob); once the
  # retries run out the recording fails the way a failed step does (#293).
  retry_on(*TRANSIENT_ERRORS, wait: :polynomially_longer, attempts: RETRY_ATTEMPTS) do |job, error|
    job.give_up(error.message)
  end

  def perform(voice_recording_id, fotheidil_video_id = nil)
    voice_recording = VoiceRecording.find(voice_recording_id)

    result = Fotheidil::ProcessVideoOperation.call(
      voice_recording: voice_recording,
      fotheidil_video_id: fotheidil_video_id
    )

    report_failure(voice_recording, result[:error]) unless result.success?
  end

  def give_up(error_message)
    voice_recording = VoiceRecording.find_by(id: arguments.first)
    return unless voice_recording

    voice_recording.transcription_failed!(error_message)
    report_failure(voice_recording, error_message)
  end

  private

  def report_failure(voice_recording, error_message)
    Rails.logger.error "ProcessFotheidilVideoJob failed: #{error_message}"
    NotificationsMailer.transcription_failed(voice_recording, error_message).deliver_later
  end
end
