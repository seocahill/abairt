# frozen_string_literal: true

# Runs a re-transcription of a recording (#133) into its TranscriptionRun.
# The work is in Transcription::RerunOperation.
class TranscriptionRerunJob < ApplicationJob
  queue_as :default

  # One Fotheidil job at a time, shared with ProcessFotheidilVideoJob, so a
  # re-run doesn't pile onto Abair. A run waits up to 30 minutes on its
  # transcript, so hold the slot long enough to cover it.
  limits_concurrency to: 1, key: "fotheidil_browser", group: "fotheidil", duration: 1.hour

  discard_on ActiveRecord::RecordNotFound

  # A network error or rate limit is retried (see ApplicationJob); once the
  # retries run out the run fails the way a failed step does (#293).
  retry_on(*TRANSIENT_ERRORS, wait: :polynomially_longer, attempts: RETRY_ATTEMPTS) do |job, error|
    job.give_up(error.message)
  end

  def perform(transcription_run_id)
    run = TranscriptionRun.find(transcription_run_id)
    return unless run.pending? # enqueued twice, or already finished

    result = Transcription::RerunOperation.call(transcription_run: run)
    return if result.success?

    report_failure(run, result[:error])
  end

  def give_up(error_message)
    run = TranscriptionRun.find_by(id: arguments.first)
    return unless run&.pending?

    run.fail!(error_message)
    report_failure(run, error_message)
  end

  private

  def report_failure(run, error_message)
    NotificationsMailer.transcription_failed(run.voice_recording, "Re-transcription: #{error_message}").deliver_later
  end
end
