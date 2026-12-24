# frozen_string_literal: true

module Fotheidil
  # Steps shared by the operations that wait on a Fotheidil job: wait until the
  # transcript is ready, then keep the well-formed segments. Both read the job
  # id from ctx[:fotheidil_video_id] and set ctx[:error] when they fail. A
  # network error or rate limit is raised for the job to retry (#293).
  #
  # Called with `wait: false` (how the jobs call it, #294), the transcript is
  # asked for once. If it isn't ready the step returns Pending, which the
  # operation wires to an End(:pending), and the job checks again later
  # instead of sleeping in a worker. The run fails once ctx[:transcription_deadline]
  # has passed, setting ctx[:job_abandoned] so the operation can let the dead
  # job go. Without `wait:`, the step blocks as it always has, which keeps the
  # console path simple.
  module TranscriptSteps
    # The signal a step returns when what it waits on isn't ready yet.
    class Pending < Trailblazer::Activity::Signal; end

    TRANSCRIPTION_TIMEOUT_ERROR = "Timeout waiting for transcription to appear on Fotheidil"

    def wait_for_transcription(ctx, wait: true, timeout: 1800, interval: 30, **)
      fotheidil_video_id = ctx[:fotheidil_video_id]

      unless fotheidil_video_id
        ctx[:error] = "No fotheidil_video_id available"
        return false
      end

      return check_transcription(ctx, fotheidil_video_id) unless wait

      Rails.logger.info "Waiting for Fotheidil transcription (job #{fotheidil_video_id}, timeout: #{timeout}s)..."

      service = Fotheidil::ApiService.new
      start_time = Time.current

      loop do
        transcript = service.transcript(fotheidil_video_id)

        # nil means recognition is still running; an empty array means it
        # finished with nothing, which parse_segments reports straight away
        unless transcript.nil?
          Rails.logger.info "Transcription ready after #{(Time.current - start_time).round}s"
          ctx[:transcript] = transcript
          return true
        end

        return transcription_timed_out(ctx) if Time.current - start_time > timeout

        Rails.logger.debug { "Not transcribed yet, checking again in #{interval}s..." }
        sleep interval
      end
    rescue *ApplicationJob::TRANSIENT_ERRORS
      raise
    rescue => e
      ctx[:error] = "Error waiting for transcription: #{e.message}"
      Rails.logger.error ctx[:error]
      false
    end

    # Keep only well-formed segments - a segment missing its timings cannot be
    # turned into a dictionary entry downstream
    def parse_segments(ctx, **)
      segments = Array(ctx[:transcript]).select do |segment|
        segment["startTimeSeconds"].present? && segment["endTimeSeconds"].present? && segment["text"].present?
      end

      if segments.blank?
        ctx[:error] = "No segments found"
        ctx[:job_abandoned] = true
        return false
      end

      ctx[:segments] = segments
      Rails.logger.info "Parsed #{segments.length} segments"
      true
    end

    private

    # Asks for the transcript once: true when it's ready, Pending while
    # recognition runs and the deadline hasn't passed.
    def check_transcription(ctx, fotheidil_video_id)
      transcript = Fotheidil::ApiService.new.transcript(fotheidil_video_id)

      unless transcript.nil?
        Rails.logger.info "Transcription for Fotheidil job #{fotheidil_video_id} is ready"
        ctx[:transcript] = transcript
        return true
      end

      deadline = ctx[:transcription_deadline]
      return transcription_timed_out(ctx) if deadline.nil? || deadline.past?

      Rails.logger.info "Fotheidil job #{fotheidil_video_id} not transcribed yet; checking again later"
      Pending
    end

    def transcription_timed_out(ctx)
      ctx[:error] = TRANSCRIPTION_TIMEOUT_ERROR
      ctx[:job_abandoned] = true
      Rails.logger.error ctx[:error]
      false
    end
  end
end
