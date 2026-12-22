# frozen_string_literal: true

require "test_helper"

class ImportVoiceRecordingJobTest < ActiveJob::TestCase
  setup do
    @voice_recording = VoiceRecording.create!(owner: users(:one), title: "Imported", import_status: "pending")
  end

  # #293: it used to enqueue a job class that doesn't exist, so a successful
  # download ended as "failed" and waited for the fixer.
  test "a finished import is completed and handed to transcription" do
    Importers::Youtube.expects(:import_to_record).with(@voice_recording, "https://youtu.be/x", title: "Imported").returns(true)
    attach_media # what a successful importer does

    assert_enqueued_with(job: ProcessFotheidilVideoJob, args: [@voice_recording.id]) do
      ImportVoiceRecordingJob.perform_now(@voice_recording.id, "https://youtu.be/x", "Importers::Youtube", title: "Imported")
    end

    assert_equal "completed", @voice_recording.reload.import_status
  end

  test "an importer that gives up without media fails the import and transcribes nothing" do
    Importers::Youtube.stubs(:import_to_record).returns(false)

    error = assert_raises(RuntimeError) do
      ImportVoiceRecordingJob.perform_now(@voice_recording.id, "https://youtu.be/x", "Importers::Youtube")
    end

    assert_includes error.message, "without any media"
    assert_no_enqueued_jobs(only: ProcessFotheidilVideoJob)
    assert_equal "failed", @voice_recording.reload.import_status
  end

  test "a download that drops is retried, and the import stays processing meanwhile" do
    Importers::RteIe.stubs(:import_to_record).raises(Net::ReadTimeout)

    assert_enqueued_with(job: ImportVoiceRecordingJob) do
      ImportVoiceRecordingJob.perform_now(@voice_recording.id, "https://rte.ie/x", "Importers::RteIe")
    end

    assert_no_enqueued_jobs(only: ProcessFotheidilVideoJob)
    assert_equal "processing", @voice_recording.reload.import_status
  end

  test "when the retries run out the import fails" do
    Importers::RteIe.stubs(:import_to_record).raises(Net::ReadTimeout)

    ImportVoiceRecordingJob.perform_later(@voice_recording.id, "https://rte.ie/x", "Importers::RteIe")
    4.times { perform_enqueued_jobs(only: ImportVoiceRecordingJob) }
    assert_equal "processing", @voice_recording.reload.import_status

    assert_raises(Net::ReadTimeout) { perform_enqueued_jobs(only: ImportVoiceRecordingJob) }
    assert_equal "failed", @voice_recording.reload.import_status
  end

  test "an importer error fails the import" do
    Importers::RteIe.stubs(:import_to_record).raises(ArgumentError, "no audio on the page")

    assert_raises(ArgumentError) do
      ImportVoiceRecordingJob.perform_now(@voice_recording.id, "https://rte.ie/x", "Importers::RteIe")
    end

    assert_no_enqueued_jobs(only: ProcessFotheidilVideoJob)
    assert_equal "failed", @voice_recording.reload.import_status
  end

  private

  def attach_media
    @voice_recording.media.attach(io: file_fixture("deasaigh.mp3").open, filename: "deasaigh.mp3", content_type: "audio/mpeg")
  end
end
