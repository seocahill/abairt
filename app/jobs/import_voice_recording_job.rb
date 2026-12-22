class ImportVoiceRecordingJob < ApplicationJob
  queue_as :default

  # A dropped download is retried (see ApplicationJob); once the retries run
  # out the import fails like any other error.
  retry_on(*TRANSIENT_ERRORS, wait: :polynomially_longer, attempts: RETRY_ATTEMPTS) do |job, error|
    VoiceRecording.find_by(id: job.arguments.first)&.update!(import_status: "failed")
    raise error
  end

  def perform(voice_recording_id, url, importer_class, title: nil)
    voice_recording = VoiceRecording.find(voice_recording_id)

    # Skip if already completed successfully and has dictionary entries
    if voice_recording.import_status == 'completed' && voice_recording.dictionary_entries.exists?
      Rails.logger.info "Voice recording import skipped - already completed for ID: #{voice_recording.id}"
      return
    end

    voice_recording.update!(import_status: 'processing')

    # Call the importer's import_to_record method (we need to modify importers)
    if importer_class == 'Importers::RteIe'
      Importers::RteIe.import_to_record(voice_recording, url, title: title)
    elsif importer_class == 'Importers::CanuintIe'
      Importers::CanuintIe.import_to_record(voice_recording, url)
    elsif importer_class == 'Importers::Youtube'
      Importers::Youtube.import_to_record(voice_recording, url, title: title)
    end

    # The importers return false rather than raise when a download fails
    raise "Import finished without any media from #{url}" unless voice_recording.reload.media.attached?

    voice_recording.update!(import_status: 'completed')
    Rails.logger.info "Voice recording import completed for ID: #{voice_recording.id}"

    # Transcribe it the way an upload is (VoiceRecordingsController#create)
    ProcessFotheidilVideoJob.perform_later(voice_recording.id)

  rescue *TRANSIENT_ERRORS
    raise # retry_on above retries it; the import stays "processing" meanwhile
  rescue => e
    voice_recording.update!(import_status: 'failed')
    Rails.logger.error "Voice recording import failed for ID: #{voice_recording.id} - #{e.message}"
    raise e
  end
end
