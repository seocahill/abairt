# frozen_string_literal: true

# Runs a re-transcription of a recording (#133) into its TranscriptionRun.
# The work is in Transcription::RerunOperation. While the transcript isn't
# ready the job enqueues itself again to check in CHECK_AGAIN_IN, rather than
# sleeping in a worker (#294).
class TranscriptionRerunJob < ApplicationJob
  queue_as :default

  CHECK_AGAIN_IN = 30.seconds

  # One abair.ie submission or check at a time, shared with
  # ProcessFotheidilVideoJob, so a re-run doesn't pile onto the API. A check
  # holds the slot for about a second and a submission for the upload.
  limits_concurrency to: 1, key: "abair_api", group: "fotheidil", duration: 15.minutes

  discard_on ActiveRecord::RecordNotFound

  # A network error or rate limit is retried (see ApplicationJob); once the
  # retries run out the run fails the way a failed step does (#293).
  retry_on(*TRANSIENT_ERRORS, wait: :polynomially_longer, attempts: RETRY_ATTEMPTS) do |job, error|
    job.give_up(error.message)
  end

  def perform(transcription_run_id)
    run = TranscriptionRun.find(transcription_run_id)
    return unless run.pending? # enqueued twice, or already finished

    result = Transcription::RerunOperation.call(transcription_run: run, wait: false)

    case result.terminus.to_h[:semantic]
    when :pending then check_again
    when :failure then report_failure(run, result[:error])
    end
  end

  def give_up(error_message)
    run = TranscriptionRun.find_by(id: arguments.first)
    return unless run&.pending?

    run.fail!(error_message)
    report_failure(run, error_message)
  end

  private

  # A new job rather than retry_job, so the checks don't use up the retries
  # retry_on allows for network errors.
  def check_again
    self.class.set(wait: CHECK_AGAIN_IN).perform_later(*arguments)
  end

  def report_failure(run, error_message)
    NotificationsMailer.transcription_failed(run.voice_recording, "Re-transcription: #{error_message}").deliver_later
  end
end
