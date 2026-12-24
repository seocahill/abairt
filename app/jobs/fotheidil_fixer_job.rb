class FotheidilFixerJob < ApplicationJob
  queue_as :default

  def perform
    # Find the most recent VoiceRecording that needs fixing, in priority order:
    # 1. Has video_id but missing segments (transcription incomplete)
    # 2. Has segments but incomplete entries (entry creation incomplete)
    # 3. Has media but no video_id (upload failed)

    voice_recording = VoiceRecording
      .joins(:media_attachment)
      .where(diarization_status: ["processing", "failed", nil])
      .where("import_status IS NULL OR import_status != ?", "skipped")
      .order(created_at: :desc)
      .find do |vr|
        # Still being checked by ProcessFotheidilVideoJob (#294): not stuck
        next false if checks_running?(vr)

        # Priority 1: Has video ID but missing segments
        next true if vr.fotheidil_video_id.present? && vr.segments.blank?

        # Priority 2: Has segments but incomplete entries
        next true if vr.segments.present? && !vr.fully_transcribed?

        # Priority 3: Has media but no video ID
        next true if vr.fotheidil_video_id.blank? && vr.dictionary_entries_count.zero?

        false
      end

    return unless voice_recording

    Rails.logger.info "FotheidilFixerJob retrying VoiceRecording #{voice_recording.id}"

    # Retry processing with the existing fotheidil_video_id (or nil to trigger upload)
    ProcessFotheidilVideoJob.perform_later(voice_recording.id, voice_recording.fotheidil_video_id)
  end

  private

  # A processing recording whose transcript, or whose lines, are still within
  # the time ProcessVideoOperation waits for them.
  def checks_running?(voice_recording)
    return false unless voice_recording.diarization_status == "processing"

    deadline = checks_deadline(voice_recording)
    deadline.present? && deadline.future?
  end

  def checks_deadline(voice_recording)
    submitted_at = voice_recording.submitted_at.presence&.then { Time.iso8601(it) }
    saved_at = voice_recording.segments_saved_at.presence&.then { Time.iso8601(it) }
    return saved_at + Fotheidil::ProcessVideoOperation::ENTRIES_TIMEOUT if saved_at && (submitted_at.nil? || saved_at >= submitted_at)

    submitted_at && submitted_at + Fotheidil::TranscriptSteps::TRANSCRIPTION_TIMEOUT
  end
end
