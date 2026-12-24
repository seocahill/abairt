# frozen_string_literal: true

require "test_helper"

class TranscriptionRerunJobTest < ActiveJob::TestCase
  include ActionMailer::TestHelper

  setup do
    @run = TranscriptionRun.create!(voice_recording: voice_recordings(:two), requested_by: users(:admin))
  end

  test "runs the re-transcription for the run without waiting" do
    Transcription::RerunOperation.expects(:call).with(transcription_run: @run, wait: false).returns(operation_result(:success))

    assert_no_enqueued_emails do
      assert_no_enqueued_jobs(only: TranscriptionRerunJob) do
        TranscriptionRerunJob.perform_now(@run.id)
      end
    end
  end

  test "sends the failed-transcription email when the run fails" do
    Transcription::RerunOperation.stubs(:call).returns(operation_result(:failure, error: "Upload error: boom"))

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

  # #294: check, don't sleep
  test "submits once, checks again every 30 seconds while the transcript isn't ready, and ends ready" do
    attach_media
    Fotheidil::ApiService.any_instance.expects(:submit).once.returns(9001)
    Fotheidil::ApiService.any_instance.expects(:transcript).with("9001").times(3).returns(nil, nil, transcript)
    forbid_sleep

    freeze_time do
      assert_enqueued_with(job: TranscriptionRerunJob, args: [@run.id], at: 30.seconds.from_now) do
        TranscriptionRerunJob.perform_now(@run.id)
      end
    end
    assert_predicate @run.reload, :pending?
    assert_equal "9001", @run.fotheidil_video_id

    perform_enqueued_jobs(only: TranscriptionRerunJob)
    assert_enqueued_jobs 1, only: TranscriptionRerunJob
    perform_enqueued_jobs(only: TranscriptionRerunJob)

    assert_predicate @run.reload, :ready?
    assert_no_enqueued_jobs(only: TranscriptionRerunJob)
  end

  test "after an interruption the run's job id is reused, not submitted again" do
    attach_media
    @run.update!(fotheidil_video_id: "9001", started_at: 10.minutes.ago)
    Fotheidil::ApiService.any_instance.expects(:submit).never
    Fotheidil::ApiService.any_instance.expects(:transcript).with("9001").returns(transcript)
    forbid_sleep

    TranscriptionRerunJob.perform_now(@run.id)

    assert_predicate @run.reload, :ready?
  end

  test "an hour after the run started with no transcript, the run fails with a timeout" do
    attach_media
    @run.update!(fotheidil_video_id: "9001", started_at: 61.minutes.ago)
    Fotheidil::ApiService.any_instance.stubs(:transcript).returns(nil)
    forbid_sleep

    error = "Re-transcription: Timeout waiting for transcription to appear on Fotheidil"
    assert_enqueued_email_with NotificationsMailer, :transcription_failed, args: [@run.voice_recording, error] do
      TranscriptionRerunJob.perform_now(@run.id)
    end
    assert_predicate @run.reload, :failed?
    assert_no_enqueued_jobs(only: TranscriptionRerunJob)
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

  private

  def operation_result(semantic, error: nil)
    stub(terminus: stub(to_h: {semantic:}), success?: semantic == :success).tap do |result|
      result.stubs(:[]).with(:error).returns(error)
    end
  end

  def attach_media
    @run.voice_recording.media.attach(io: File.open(file_fixture("deasaigh.mp3")), filename: "deasaigh.mp3", content_type: "audio/mpeg")
  end

  def transcript
    [{"id" => "1", "startTimeSeconds" => 0.0, "endTimeSeconds" => 5.0, "text" => "Line one", "speaker" => "SPEAKER_00"}]
  end

  def forbid_sleep
    Transcription::RerunOperation.any_instance.stubs(:sleep).raises("slept in a worker")
  end
end
