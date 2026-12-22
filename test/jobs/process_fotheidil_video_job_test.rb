# frozen_string_literal: true

require "test_helper"

class ProcessFotheidilVideoJobTest < ActiveJob::TestCase
  include ActionMailer::TestHelper

  setup do
    @voice_recording = VoiceRecording.create!(
      owner: users(:one),
      title: "Test Recording",
      description: "Test",
      source: "fotheidil",
      fotheidil_video_id: "1141"
    )
    @voice_recording.media.attach(
      io: File.open(Rails.root.join("test/fixtures/files/deasaigh.mp3")),
      filename: "deasaigh.mp3"
    )
  end

  test "calls ProcessVideoOperation with correct params" do
    # Mock the operation
    Fotheidil::ProcessVideoOperation.expects(:call).with(
      voice_recording: @voice_recording,
      fotheidil_video_id: "1141"
    ).returns(
      Struct.new(:success?).new(true)
    )

    ProcessFotheidilVideoJob.perform_now(@voice_recording.id, "1141")
  end

  test "handles operation failure gracefully" do
    # Mock operation to fail
    result = mock("result")
    result.stubs(:success?).returns(false)
    result.stubs(:[]).with(:error).returns("Test error")

    Fotheidil::ProcessVideoOperation.stubs(:call).returns(result)

    assert_nothing_raised do
      ProcessFotheidilVideoJob.perform_now(@voice_recording.id, "1141")
    end
  end

  # #293: abair.ie busy on submission
  test "a 503 on submission is retried, and the recording is not marked failed" do
    stub_submission(code: 503, message: "Service Unavailable")

    assert_no_enqueued_emails do
      assert_enqueued_with(job: ProcessFotheidilVideoJob, args: [@voice_recording.id]) do
        ProcessFotheidilVideoJob.perform_now(@voice_recording.id)
      end
    end

    @voice_recording.reload
    assert_not_equal "failed", @voice_recording.diarization_status
    assert_nil @voice_recording.last_error
  end

  test "after the fifth 503 the recording fails with the error, and one email goes out" do
    stub_submission(code: 503, message: "Service Unavailable").times(5)

    ProcessFotheidilVideoJob.perform_later(@voice_recording.id)
    4.times { perform_enqueued_jobs(only: ProcessFotheidilVideoJob) }
    assert_not_equal "failed", @voice_recording.reload.diarization_status

    assert_enqueued_email_with NotificationsMailer, :transcription_failed, args: [@voice_recording, "Abair API 503: Service Unavailable"] do
      perform_enqueued_jobs(only: ProcessFotheidilVideoJob)
    end

    @voice_recording.reload
    assert_equal "failed", @voice_recording.diarization_status
    assert_equal "Abair API 503: Service Unavailable", @voice_recording.last_error
    assert_predicate @voice_recording.failed_at, :present?
    assert_no_enqueued_jobs(only: ProcessFotheidilVideoJob)
    assert_enqueued_emails 1
  end

  test "a 400 on submission fails at once, as before" do
    stub_submission(code: 400, message: "Bad request").once

    assert_enqueued_email_with NotificationsMailer, :transcription_failed, args: [@voice_recording, "Upload error: Abair API 400: Bad request"] do
      ProcessFotheidilVideoJob.perform_now(@voice_recording.id)
    end

    assert_no_enqueued_jobs(only: ProcessFotheidilVideoJob)
    @voice_recording.reload
    assert_equal "failed", @voice_recording.diarization_status
    assert_equal "Upload error: Abair API 400: Bad request", @voice_recording.last_error
  end

  test "a recording deleted while its retry waited is left alone when the retries run out" do
    job = ProcessFotheidilVideoJob.new(0)

    assert_no_enqueued_emails { job.give_up("Abair API 503: Service Unavailable") }
  end

  private

  # A new upload: no job id yet, so the audio is submitted to abair.ie.
  def stub_submission(code:, message:)
    @voice_recording.update!(fotheidil_video_id: nil)
    Fotheidil::ProcessVideoOperation.any_instance.stubs(:prepare_audio_track).returns(true)
    Fotheidil::MediaSubmissionService.any_instance.stubs(:prepare_upload).returns(Rails.root.join("test/fixtures/files/deasaigh.mp3").to_s)
    Fotheidil::ApiService.stubs(:api_key).returns("test_key")

    response = stub(code:, success?: false, parsed_response: {"message" => message}, body: {message:}.to_json)
    HTTParty.expects(:post).with { |url, _options| url.end_with?("/subtitles") }.returns(response)
  end
end
