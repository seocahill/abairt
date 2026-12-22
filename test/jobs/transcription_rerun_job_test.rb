# frozen_string_literal: true

require "test_helper"

class TranscriptionRerunJobTest < ActiveJob::TestCase
  include ActionMailer::TestHelper

  setup do
    @run = TranscriptionRun.create!(voice_recording: voice_recordings(:two), requested_by: users(:admin))
  end

  test "runs the re-transcription for the run" do
    Transcription::RerunOperation.expects(:call).with(transcription_run: @run).returns(stub(success?: true))

    assert_no_enqueued_emails do
      TranscriptionRerunJob.perform_now(@run.id)
    end
  end

  test "sends the failed-transcription email when the run fails" do
    Transcription::RerunOperation.stubs(:call).returns(stub(success?: false).tap { |result| result.stubs(:[]).with(:error).returns("Upload error: boom") })

    assert_enqueued_email_with NotificationsMailer, :transcription_failed, args: [@run.voice_recording, "Re-transcription: Upload error: boom"] do
      TranscriptionRerunJob.perform_now(@run.id)
    end
  end

  test "a run that already finished is not run again or reported as failed" do
    @run.update!(status: :ready, fotheidil_video_id: "9001", finished_at: Time.current)
    Transcription::RerunOperation.expects(:call).never

    assert_no_enqueued_emails do
      TranscriptionRerunJob.perform_now(@run.id)
    end
  end

  test "a deleted run is dropped quietly" do
    Transcription::RerunOperation.expects(:call).never

    assert_nothing_raised { TranscriptionRerunJob.perform_now(0) }
  end

  test "shares one Fotheidil slot with the import pipeline" do
    rerun = TranscriptionRerunJob.new(@run.id)
    import = ProcessFotheidilVideoJob.new(@run.voice_recording_id)

    assert_equal import.concurrency_key, rerun.concurrency_key
    assert_equal 1, TranscriptionRerunJob.concurrency_limit
  end

  # #293
  test "a network error is retried and the run stays pending with any job id it has" do
    @run.voice_recording.media.attach(io: File.open(file_fixture("deasaigh.mp3")), filename: "deasaigh.mp3", content_type: "audio/mpeg")
    @run.update!(fotheidil_video_id: "9001")
    Fotheidil::ApiService.any_instance.stubs(:transcript).raises(Net::ReadTimeout)
    Fotheidil::ApiService.any_instance.expects(:submit).never

    assert_no_enqueued_emails do
      assert_enqueued_with(job: TranscriptionRerunJob, args: [@run.id]) do
        TranscriptionRerunJob.perform_now(@run.id)
      end
    end

    assert_predicate @run.reload, :pending?
    assert_equal "9001", @run.fotheidil_video_id
  end

  test "when the retries run out the run fails with the error and the email goes out" do
    Transcription::RerunOperation.stubs(:call).raises(Fotheidil::ApiService::TransientError, "Abair API 503: Service Unavailable")

    TranscriptionRerunJob.perform_later(@run.id)
    4.times { perform_enqueued_jobs(only: TranscriptionRerunJob) }
    assert_predicate @run.reload, :pending?

    assert_enqueued_email_with NotificationsMailer, :transcription_failed, args: [@run.voice_recording, "Re-transcription: Abair API 503: Service Unavailable"] do
      perform_enqueued_jobs(only: TranscriptionRerunJob)
    end

    @run.reload
    assert_predicate @run, :failed?
    assert_equal "Abair API 503: Service Unavailable", @run.error
    assert_predicate @run.finished_at, :present?
    assert_no_enqueued_jobs(only: TranscriptionRerunJob)
  end

  test "a run that finished while its retry waited is not failed when the retries run out" do
    @run.update!(status: :ready, fotheidil_video_id: "9001", finished_at: Time.current)

    assert_no_enqueued_emails { TranscriptionRerunJob.new(@run.id).give_up("Abair API 503") }
    assert_predicate @run.reload, :ready?
  end
end
