# frozen_string_literal: true

module Fotheidil
  # Trailblazer operation for processing Fotheidil videos
  # Handles submission, transcription, entry creation, and publishing via the
  # Abair API (see Fotheidil::ApiService)
  #
  # Usage:
  #   result = Fotheidil::ProcessVideoOperation.call(
  #     voice_recording: voice_recording,
  #     fotheidil_video_id: "1141" # Optional: use an existing transcription job
  #   )
  #
  #   if result.success?
  #     result[:voice_recording] # Updated voice recording
  #   else
  #     result[:error] # Error message, also kept on voice_recording.last_error
  #   end
  #
  # A network error or abair.ie rate limit (ApplicationJob::TRANSIENT_ERRORS)
  # is raised rather than turned into a failed step, so ProcessFotheidilVideoJob
  # can retry it (#293).
  #
  # The job id is kept on the recording as soon as the audio is submitted, with
  # `submitted_at`, and reused by any later run while the recording isn't
  # completed, so a run stopped mid-wait (a deploy) never uploads the audio
  # again (#294).
  #
  # Called with `wait: false`, as ProcessFotheidilVideoJob does, nothing
  # sleeps: while the transcript or the lines aren't ready the operation ends
  # at End(:pending) and the job checks again later. A later check whose
  # lines are already queued goes straight to waiting for them. A transcript
  # that never comes (or comes back empty) lets the job go, so the next retry
  # submits the audio afresh.
  # Without `wait:` it blocks until done, as on the console:
  #
  #   result = Fotheidil::ProcessVideoOperation.call(voice_recording:, wait: false)
  #   result.terminus.to_h[:semantic] # => :pending, :success, :failure or :already_completed
  class ProcessVideoOperation < Trailblazer::Operation
    include TranscriptSteps

    # Override call to show wtf? output in development
    # def self.call(options = {})
    #   if Rails.env.development?
    #     Trailblazer::Developer.wtf?(self, options)
    #   else
    #     super
    #   end
    # end
    step :validate_voice_recording
    step :lines_queued?, Output(:success) => Id(:wait_for_entries), Output(:failure) => Track(:success)
    step :check_not_already_completed, Output(:failure) => End(:already_completed)
    step :prepare_audio_track
    step :determine_video_source
    step :wait_for_transcription, Output(Pending, :pending) => End(:pending)
    step :parse_segments
    step :save_segments
    step :calculate_duration
    step :check_segments
    step :create_entries
    step :wait_for_entries, Output(Pending, :pending) => End(:pending)
    step :publish
    left :mark_as_failed

    # Validate voice recording exists and has media
    def validate_voice_recording(ctx, voice_recording:, **)
      unless voice_recording
        ctx[:error] = "Voice recording is required"
        return false
      end

      unless voice_recording.media.attached?
        ctx[:error] = "Voice recording must have media attached"
        return false
      end

      ctx[:voice_recording] = voice_recording
      true
    end

    # Check if already completed (skip processing if done)
    def check_not_already_completed(ctx, voice_recording:, **)
      return true if voice_recording.segments.blank?

      if voice_recording.fully_transcribed?
        Rails.logger.info "VoiceRecording #{voice_recording.id} already completed"
        ctx[:error] = "Already completed"
        return false
      end

      true
    end

    # Downsample MP3 media to 128kbps mono 16kHz and store as audio_track.
    # Keeps upload sizes well under the 100MB Fotheidil limit (e.g. 320kbps
    # 47-min file goes from ~113MB to ~27MB). Skipped if already attached.
    def prepare_audio_track(ctx, voice_recording:, **)
      return true if voice_recording.audio_track.attached?
      return true unless voice_recording.media.content_type == "audio/mpeg"

      Rails.logger.info "Preparing audio_track for VoiceRecording##{voice_recording.id}..."

      voice_recording.media.open do |input|
        Tempfile.create(["audio_track", ".mp3"], binmode: true) do |output|
          success = system(
            "ffmpeg", "-i", input.path,
            "-vn",
            "-acodec", "libmp3lame",
            "-b:a", "128k",
            "-ac", "1",
            "-ar", "16000",
            "-y",
            output.path,
            err: File::NULL
          )

          unless success
            ctx[:error] = "Audio downsampling failed for VoiceRecording##{voice_recording.id}"
            return false
          end

          voice_recording.audio_track.attach(
            io: File.open(output.path),
            filename: "#{voice_recording.media.filename.base}_track.mp3",
            content_type: "audio/mpeg"
          )
        end
      end

      Rails.logger.info "audio_track prepared for VoiceRecording##{voice_recording.id}"
      true
    rescue *ApplicationJob::TRANSIENT_ERRORS
      raise
    rescue => e
      ctx[:error] = "Audio downsampling error: #{e.message}"
      false
    end

    # Use the job id given, else the one the recording already holds unless it
    # completed, else submit the audio as a new job
    def determine_video_source(ctx, voice_recording:, fotheidil_video_id: nil, **)
      fotheidil_video_id = voice_recording.fotheidil_video_id if fotheidil_video_id.blank? && voice_recording.diarization_status != "completed"
      return submit_media(ctx, voice_recording) if fotheidil_video_id.blank?

      Rails.logger.info "Using existing Fotheidil video ID: #{fotheidil_video_id}"
      keep_existing_job(voice_recording, fotheidil_video_id.to_s)
      wait_on_job(ctx, voice_recording)
    end

    # Submit media to the Abair API and keep the job id at once
    def submit_media(ctx, voice_recording)
      job_id = Fotheidil::MediaSubmissionService.new(voice_recording).call
      voice_recording.update!(fotheidil_video_id: job_id, submitted_at: Time.current.iso8601, diarization_status: "processing", lines_queued_at: nil)
      wait_on_job(ctx, voice_recording)
    rescue *ApplicationJob::TRANSIENT_ERRORS
      raise
    rescue => e
      ctx[:error] = "Upload error: #{e.message}"
      Rails.logger.error ctx[:error]
      false
    end

    # A re-check of the job already being processed changes nothing. Otherwise
    # (an id typed in, another recording's, or a retry of a failed recording)
    # the recording is processing again from the transcript onwards; an id it
    # didn't hold before is waited for from now.
    def keep_existing_job(voice_recording, job_id)
      same_job = voice_recording.fotheidil_video_id == job_id && voice_recording.submitted_at.present?
      return if same_job && voice_recording.diarization_status == "processing"

      voice_recording.update!(fotheidil_video_id: job_id, diarization_status: "processing", lines_queued_at: nil,
        submitted_at: same_job ? voice_recording.submitted_at : Time.current.iso8601)
    end

    def wait_on_job(ctx, voice_recording)
      ctx[:fotheidil_video_id] = voice_recording.fotheidil_video_id
      ctx[:transcription_deadline] = voice_recording.transcript_deadline
      true
    end

    # A later check (`wait: false`) on a recording whose lines for this job
    # are queued goes straight to waiting for them (and publishing once
    # they're all made), without fetching the transcript or queueing them
    # again.
    def lines_queued?(ctx, voice_recording:, fotheidil_video_id: nil, wait: true, **)
      return false if wait

      voice_recording.diarization_status == "processing" &&
        voice_recording.lines_queued_at.present? &&
        [nil, "", voice_recording.fotheidil_video_id].include?(fotheidil_video_id&.to_s)
    end

    # Save segments to voice recording
    def save_segments(ctx, voice_recording:, **)
      segments = ctx[:segments]
      fotheidil_video_id = ctx[:fotheidil_video_id]

      voice_recording.update!(
        segments: segments,
        fotheidil_video_id: fotheidil_video_id,
        diarization_status: "processing",
        lines_queued_at: nil
      )

      Rails.logger.info "Saved #{segments.length} segments to VoiceRecording #{voice_recording.id}"
      true
    rescue *ApplicationJob::TRANSIENT_ERRORS
      raise
    rescue => e
      ctx[:error] = "Failed to save segments: #{e.message}"
      false
    end

    # Calculate duration from media file
    def calculate_duration(ctx, voice_recording:, **)
      return true if voice_recording.duration_seconds.present? && voice_recording.duration_seconds.positive?

      Rails.logger.info "Calculating duration for VoiceRecording #{voice_recording.id}..."

      voice_recording.media.open do |file|
        duration = voice_recording.calculate_duration(file.path)

        if duration.present? && duration.positive?
          voice_recording.update!(duration_seconds: duration)
          Rails.logger.info "Duration calculated: #{duration}s"
          true
        else
          ctx[:error] = "Failed to calculate duration"
          false
        end
      end
    rescue *ApplicationJob::TRANSIENT_ERRORS
      raise
    rescue => e
      ctx[:error] = "Duration calculation error: #{e.message}"
      Rails.logger.error ctx[:error]
      false
    end

    # The API returns every segment at once, so there is nothing to wait for;
    # just note when the segments look short of the recording's length
    def check_segments(ctx, voice_recording:, **)
      checker = Fotheidil::SegmentUploadChecker.new(voice_recording)
      Rails.logger.warn "Segments for VoiceRecording #{voice_recording.id} may be incomplete: #{checker.status_message}" unless checker.complete?
      true
    end

    # Create dictionary entries from segments
    def create_entries(ctx, voice_recording:, **)
      Rails.logger.info "Creating dictionary entries..."

      Fotheidil::CreateSpeakerEntriesService.new(voice_recording).call
      voice_recording.update!(lines_queued_at: Time.current.iso8601)

      Rails.logger.info "Queued dictionary entry creation"
      true
    rescue *ApplicationJob::TRANSIENT_ERRORS
      raise
    rescue => e
      ctx[:error] = "Failed to create entries: #{e.message}"
      false
    end

    # Wait for entries to be created. With `wait: false` the count is checked
    # once: Pending until every line exists, failing once no line has been made
    # for VoiceRecording::LINES_TIMEOUT (see VoiceRecording#lines_deadline).
    def wait_for_entries(ctx, voice_recording:, wait: true, timeout: 300, **)
      return check_entries(ctx, voice_recording) unless wait

      Rails.logger.info "Waiting for dictionary entries to be created (timeout: #{timeout}s)..."

      start_time = Time.current

      loop do
        voice_recording.reload
        return true if entries_created?(voice_recording)
        return entries_timed_out(ctx, voice_recording) if Time.current - start_time > timeout

        sleep 5
      end
    end

    def check_entries(ctx, voice_recording)
      voice_recording.reload
      return true if entries_created?(voice_recording)

      deadline = voice_recording.lines_deadline
      return entries_timed_out(ctx, voice_recording) if deadline.nil? || deadline.past?

      Rails.logger.info "Dictionary entries for VoiceRecording #{voice_recording.id}: #{voice_recording.dictionary_entries_count}/#{voice_recording.expected_entries_count}; checking again later"
      Pending
    end

    def entries_created?(voice_recording)
      current_count = voice_recording.dictionary_entries_count
      expected_count = voice_recording.expected_entries_count
      return false if current_count < expected_count

      Rails.logger.info "All entries created (#{current_count}/#{expected_count})"
      true
    end

    def entries_timed_out(ctx, voice_recording)
      ctx[:error] = "Timeout waiting for entries (#{voice_recording.dictionary_entries_count}/#{voice_recording.expected_entries_count} completed)"
      Rails.logger.error ctx[:error]
      false
    end

    # Mark as completed
    def publish(ctx, voice_recording:, **)
      voice_recording.update!(diarization_status: "completed", import_status: "completed", last_error: nil, failed_at: nil)
      Rails.logger.info "VoiceRecording #{voice_recording.id} processing completed"
      true
    rescue *ApplicationJob::TRANSIENT_ERRORS
      raise
    rescue => e
      ctx[:error] = "Failed to publish: #{e.message}"
      false
    end

    # Mark as failed. A job whose transcript never came, or came back empty,
    # is let go, so FotheidilFixerJob's retry submits the audio afresh rather
    # than waiting on the dead job again.
    def mark_as_failed(ctx, voice_recording: nil, **)
      error = ctx[:error]
      return true unless voice_recording

      voice_recording.assign_attributes(fotheidil_video_id: nil, submitted_at: nil) if ctx[:job_abandoned]
      voice_recording.transcription_failed!(error)
      Rails.logger.error "Fotheidil processing failed for VoiceRecording #{voice_recording.id}: #{error}"
      true
    end
  end
end
