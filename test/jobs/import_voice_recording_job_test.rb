# frozen_string_literal: true

require "test_helper"

class ImportVoiceRecordingJobTest < ActiveJob::TestCase
  setup do
    @voice_recording = VoiceRecording.create!(owner: users(:one), title: "Imported", import_status: "pending")
  end

  # #293: it used to enqueue a job class that doesn't exist, so a successful
  # download ended as "failed" and waited for the fixer.
  test "a finished import is completed and handed to transcription" do
    Importers::Youtube.expects(:import_to_record).with(@voice_recording, "https://youtu.be/x", title: "Imported")

    assert_enqueued_with(job: ProcessFotheidilVideoJob, args: [@voice_recording.id]) do
      ImportVoiceRecordingJob.perform_now(@voice_recording.id, "https://youtu.be/x", "Importers::Youtube", title: "Imported")
    end

    assert_equal "completed", @voice_recording.reload.import_status
  end

  test "a download that drops is retried" do
    Importers::RteIe.stubs(:import_to_record).raises(Net::ReadTimeout)

    assert_enqueued_with(job: ImportVoiceRecordingJob) do
      ImportVoiceRecordingJob.perform_now(@voice_recording.id, "https://rte.ie/x", "Importers::RteIe")
    end

    assert_no_enqueued_jobs(only: ProcessFotheidilVideoJob)
    assert_equal "failed", @voice_recording.reload.import_status
  end

  test "an importer error fails the import" do
    Importers::CanuintIe.stubs(:import_to_record).raises(ArgumentError, "no media on the page")

    assert_raises(ArgumentError) do
      ImportVoiceRecordingJob.perform_now(@voice_recording.id, "https://canuint.ie/x", "Importers::CanuintIe")
    end

    assert_no_enqueued_jobs(only: ProcessFotheidilVideoJob)
    assert_equal "failed", @voice_recording.reload.import_status
  end
end
