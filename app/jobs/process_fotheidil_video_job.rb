# frozen_string_literal: true

# Job to process Fotheidil videos using the ProcessVideoOperation.
#
# It never sleeps while abair.ie transcribes or the lines are made (#294): the
# operation checks once and, while the work isn't done, the job enqueues
# itself again to check in CHECK_AGAIN_IN. The job id is kept on the recording
# from submission, so a check stopped by a deploy loses nothing.
class ProcessFotheidilVideoJob < ApplicationJob
  queue_as :default

  CHECK_AGAIN_IN = 30.seconds

  # One abair.ie submission or check at a time, shared with
  # TranscriptionRerunJob so the two don't pile onto the API together. A
  # check holds the slot for a second or two (the one that finds the
  # transcript also queues the lines), a submission for the upload.
  limits_concurrency to: 1, key: "abair_api", group: "fotheidil", duration: 15.minutes

  discard_on ActiveRecord::RecordNotFound

  # A network error or rate limit is retried (see ApplicationJob); once the
  # retries run out the recording fails the way a failed step does (#293).
  retry_on(*TRANSIENT_ERRORS, wait: :polynomially_longer, attempts: RETRY_ATTEMPTS) do |job, error|
    job.give_up(error.message)
  end

  def perform(voice_recording_id, fotheidil_video_id = nil)
    voice_recording = VoiceRecording.find(voice_recording_id)

    result = Fotheidil::ProcessVideoOperation.call(
      voice_recording: voice_recording,
      fotheidil_video_id: fotheidil_video_id,
      wait: false
    )

    case result.terminus.to_h[:semantic]
    when :pending then check_again
    when :failure then report_failure(voice_recording, result[:error])
    end
  end

  def give_up(error_message)
    voice_recording = VoiceRecording.find_by(id: arguments.first)
    return unless voice_recording

    voice_recording.transcription_failed!(error_message)
    report_failure(voice_recording, error_message)
  end

  private

  # A new job rather than retry_job, so the checks don't use up the retries
  # retry_on allows for network errors.
  def check_again
    self.class.set(wait: CHECK_AGAIN_IN).perform_later(*arguments)
  end

  def report_failure(voice_recording, error_message)
    Rails.logger.error "ProcessFotheidilVideoJob failed: #{error_message}"
    NotificationsMailer.transcription_failed(voice_recording, error_message).deliver_later
  end
end
