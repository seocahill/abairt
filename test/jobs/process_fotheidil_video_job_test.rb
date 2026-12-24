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

  test "calls ProcessVideoOperation without waiting" do
    Fotheidil::ProcessVideoOperation.expects(:call).with(
      voice_recording: @voice_recording,
      fotheidil_video_id: "1141",
      wait: false
    ).returns(operation_result(:success))

    assert_no_enqueued_emails do
      assert_no_enqueued_jobs(only: ProcessFotheidilVideoJob) do
        ProcessFotheidilVideoJob.perform_now(@voice_recording.id, "1141")
      end
    end
  end

  test "a failed operation sends the failed-transcription email" do
    Fotheidil::ProcessVideoOperation.stubs(:call).returns(operation_result(:failure, error: "Test error"))

    assert_enqueued_email_with NotificationsMailer, :transcription_failed, args: [@voice_recording, "Test error"] do
      ProcessFotheidilVideoJob.perform_now(@voice_recording.id, "1141")
    end
  end

  test "a recording that is already completed is not reported as failed" do
    Fotheidil::ProcessVideoOperation.stubs(:call).returns(operation_result(:already_completed, error: "Already completed"))

    assert_no_enqueued_emails do
      assert_no_enqueued_jobs(only: ProcessFotheidilVideoJob) do
        ProcessFotheidilVideoJob.perform_now(@voice_recording.id, "1141")
      end
    end
  end

  # #294: check, don't sleep
  test "while the transcript isn't ready the job keeps the job id, returns at once and checks again in 30 seconds" do
    stub_new_upload
    stub_transcript(409)
    forbid_sleep

    travel_to Time.zone.parse("2026-12-24 10:00:00") do
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      assert_enqueued_jobs 1, only: ProcessFotheidilVideoJob do
        ProcessFotheidilVideoJob.perform_now(@voice_recording.id)
      end
      assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 1

      check = enqueued_jobs.find { |job| job["job_class"] == "ProcessFotheidilVideoJob" }
      assert_equal [@voice_recording.id], check["arguments"]
      assert_in_delta 30.seconds.from_now.to_f, Time.iso8601(check["scheduled_at"]).to_f, 1

      @voice_recording.reload
      assert_equal "9001", @voice_recording.fotheidil_video_id
      assert_equal "2026-12-24T10:00:00Z", @voice_recording.submitted_at
      assert_equal "processing", @voice_recording.diarization_status
    end
  end

  test "the check after the transcript is ready makes the lines and completes, with one submission across the runs" do
    stub_new_upload
    stub_transcript(409, 200)
    forbid_sleep
    DictionaryEntry.any_instance.stubs(:create_audio_snippet)
    DictionaryEntry.any_instance.stubs(:translate)

    ProcessFotheidilVideoJob.perform_now(@voice_recording.id)

    # The transcript is ready: lines are queued, and the job checks back for them
    assert_enqueued_jobs 2, only: ProcessDiarizationSegmentJob do
      perform_enqueued_jobs(only: ProcessFotheidilVideoJob)
    end
    @voice_recording.reload
    assert_equal 2, @voice_recording.segments.size
    assert_equal "processing", @voice_recording.diarization_status
    assert_enqueued_jobs 1, only: ProcessFotheidilVideoJob

    # The lines are made, and the next check publishes without fetching or queueing again
    perform_enqueued_jobs(only: ProcessDiarizationSegmentJob)
    assert_no_enqueued_jobs(only: ProcessDiarizationSegmentJob) do
      perform_enqueued_jobs(only: ProcessFotheidilVideoJob)
    end

    @voice_recording.reload
    assert_equal "completed", @voice_recording.diarization_status
    assert_equal 2, @voice_recording.dictionary_entries.count
    assert_no_enqueued_jobs(only: ProcessFotheidilVideoJob)
  end

  test "a lost check chain: the fixer's retry reuses the stored job id and does not submit again" do
    # Past its deadline with no check queued, so the fixer picks it up
    @voice_recording.update!(diarization_status: "processing", submitted_at: 61.minutes.ago.iso8601)
    Fotheidil::ProcessVideoOperation.any_instance.stubs(:prepare_audio_track).returns(true)
    Fotheidil::ApiService.stubs(:api_key).returns("test_key")
    Fotheidil::ApiService.any_instance.expects(:submit).never
    stub_transcript(200)
    forbid_sleep

    FotheidilFixerJob.perform_now
    assert_enqueued_with(job: ProcessFotheidilVideoJob, args: [@voice_recording.id, "1141"])

    assert_enqueued_jobs 2, only: ProcessDiarizationSegmentJob do
      perform_enqueued_jobs(only: ProcessFotheidilVideoJob)
    end
    @voice_recording.reload
    assert_equal "1141", @voice_recording.fotheidil_video_id
    assert_equal 2, @voice_recording.segments.size
  end

  test "a re-enqueued check with no job id given picks up the stored one instead of submitting" do
    @voice_recording.update!(diarization_status: "processing", submitted_at: 10.minutes.ago.iso8601)
    Fotheidil::ProcessVideoOperation.any_instance.stubs(:prepare_audio_track).returns(true)
    Fotheidil::ApiService.stubs(:api_key).returns("test_key")
    Fotheidil::ApiService.any_instance.expects(:submit).never
    stub_transcript(409)
    forbid_sleep

    assert_enqueued_with(job: ProcessFotheidilVideoJob, args: [@voice_recording.id]) do
      ProcessFotheidilVideoJob.perform_now(@voice_recording.id)
    end
    assert_equal "1141", @voice_recording.reload.fotheidil_video_id
  end

  test "an hour after submission with no transcript the recording fails with a timeout and one email" do
    @voice_recording.update!(diarization_status: "processing", submitted_at: 61.minutes.ago.iso8601)
    Fotheidil::ProcessVideoOperation.any_instance.stubs(:prepare_audio_track).returns(true)
    Fotheidil::ApiService.stubs(:api_key).returns("test_key")
    stub_transcript(409)
    forbid_sleep

    error = "Timeout waiting for transcription to appear on Fotheidil"
    assert_enqueued_email_with NotificationsMailer, :transcription_failed, args: [@voice_recording, error] do
      ProcessFotheidilVideoJob.perform_now(@voice_recording.id)
    end

    @voice_recording.reload
    assert_equal "failed", @voice_recording.diarization_status
    assert_equal error, @voice_recording.last_error
    assert_no_enqueued_jobs(only: ProcessFotheidilVideoJob)
    assert_enqueued_emails 1
  end

  test "a timed-out job is let go, so the next retry submits the audio afresh" do
    @voice_recording.update!(diarization_status: "processing", submitted_at: 61.minutes.ago.iso8601)
    Fotheidil::ProcessVideoOperation.any_instance.stubs(:prepare_audio_track).returns(true)
    Fotheidil::ApiService.stubs(:api_key).returns("test_key")
    stub_transcript(409)
    forbid_sleep

    ProcessFotheidilVideoJob.perform_now(@voice_recording.id)
    @voice_recording.reload
    assert_nil @voice_recording.fotheidil_video_id
    assert_nil @voice_recording.submitted_at

    FotheidilFixerJob.perform_now
    assert_enqueued_with(job: ProcessFotheidilVideoJob, args: [@voice_recording.id, nil])
  end

  test "no line made for half an hour after the lines were queued fails the recording" do
    @voice_recording.update!(
      diarization_status: "processing", submitted_at: 50.minutes.ago.iso8601, lines_queued_at: 31.minutes.ago.iso8601,
      segments: [{"id" => "0001", "text" => "Line one", "speaker" => "SPEAKER_00", "startTimeSeconds" => 0.5, "endTimeSeconds" => 2.5}]
    )
    HTTParty.expects(:get).never
    forbid_sleep

    assert_enqueued_email_with NotificationsMailer, :transcription_failed, args: [@voice_recording, "Timeout waiting for entries (0/1 completed)"] do
      ProcessFotheidilVideoJob.perform_now(@voice_recording.id)
    end
    assert_equal "failed", @voice_recording.reload.diarization_status
    assert_no_enqueued_jobs(only: ProcessFotheidilVideoJob)
  end

  test "a long recording whose lines keep arriving is not timed out" do
    @voice_recording.update!(
      diarization_status: "processing", submitted_at: 90.minutes.ago.iso8601, lines_queued_at: 80.minutes.ago.iso8601,
      segments: [
        {"id" => "0001", "text" => "Line one", "speaker" => "SPEAKER_00", "startTimeSeconds" => 0.5, "endTimeSeconds" => 2.5},
        {"id" => "0002", "text" => "Line two", "speaker" => "SPEAKER_00", "startTimeSeconds" => 3.0, "endTimeSeconds" => 5.0}
      ]
    )
    line_speaker = User.create!(name: "SPEAKER_00_#{@voice_recording.id}", email: "speaker_00_#{@voice_recording.id}@temporary.abairt", role: :temporary)
    DictionaryEntry.create!(voice_recording: @voice_recording, owner: users(:one), speaker: line_speaker, region_start: 0.5, region_end: 2.5,
      region_id: "0001", word_or_phrase: "Line one", created_at: 2.minutes.ago)
    HTTParty.expects(:get).never
    forbid_sleep

    assert_no_enqueued_emails do
      assert_enqueued_with(job: ProcessFotheidilVideoJob, args: [@voice_recording.id]) do
        ProcessFotheidilVideoJob.perform_now(@voice_recording.id)
      end
    end
    assert_equal "processing", @voice_recording.reload.diarization_status
  end

  test "an empty transcript fails at once and is not checked again" do
    @voice_recording.update!(diarization_status: "processing", submitted_at: 5.minutes.ago.iso8601)
    Fotheidil::ProcessVideoOperation.any_instance.stubs(:prepare_audio_track).returns(true)
    Fotheidil::ApiService.stubs(:api_key).returns("test_key")
    HTTParty.stubs(:get).returns(stub(code: 200, success?: true, parsed_response: {"transcript" => []}))

    ProcessFotheidilVideoJob.perform_now(@voice_recording.id)

    assert_equal "No segments found", @voice_recording.reload.last_error
    assert_no_enqueued_jobs(only: ProcessFotheidilVideoJob)
  end

  test "two checks back to back submit the audio once" do
    stub_new_upload
    stub_transcript(409, 409)
    forbid_sleep

    2.times { ProcessFotheidilVideoJob.perform_now(@voice_recording.id) }

    assert_equal "9001", @voice_recording.reload.fotheidil_video_id
  end

  test "a recording deleted while its check was queued is dropped quietly" do
    Fotheidil::ProcessVideoOperation.expects(:call).never

    assert_no_enqueued_emails do
      assert_nothing_raised { ProcessFotheidilVideoJob.perform_now(0) }
    end
  end

  test "checks don't use up the retries allowed for network errors" do
    Fotheidil::ProcessVideoOperation.stubs(:call).returns(operation_result(:pending))

    ProcessFotheidilVideoJob.perform_later(@voice_recording.id)
    10.times { perform_enqueued_jobs(only: ProcessFotheidilVideoJob) }

    checks = enqueued_jobs.select { |job| job["job_class"] == "ProcessFotheidilVideoJob" }
    assert_equal 1, checks.size
    assert_equal 0, checks.first["executions"]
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

  def operation_result(semantic, error: nil)
    stub(terminus: stub(to_h: {semantic:}), success?: semantic == :success).tap do |result|
      result.stubs(:[]).with(:error).returns(error)
    end
  end

  # A new upload, accepted by abair.ie as job 9001.
  def stub_new_upload
    @voice_recording.update!(fotheidil_video_id: nil)
    Fotheidil::ProcessVideoOperation.any_instance.stubs(:prepare_audio_track).returns(true)
    Fotheidil::MediaSubmissionService.any_instance.stubs(:prepare_upload).returns(Rails.root.join("test/fixtures/files/deasaigh.mp3").to_s)
    Fotheidil::ApiService.stubs(:api_key).returns("test_key")
    HTTParty.expects(:post).once.with { |url, _options| url.end_with?("/subtitles") }
      .returns(stub(code: 201, success?: true, parsed_response: {"id" => 9001}))
  end

  # The transcript endpoint answers each call in turn: 409 while recognition
  # runs, 200 with two segments when it's done.
  def stub_transcript(*codes)
    transcript = [
      {"id" => "0001", "text" => "Line one", "speaker" => "SPEAKER_00", "startTimeSeconds" => 0.5, "endTimeSeconds" => 2.5},
      {"id" => "0002", "text" => "Line two", "speaker" => "SPEAKER_01", "startTimeSeconds" => 3.0, "endTimeSeconds" => 5.0}
    ]
    responses = codes.map do |code|
      (code == 409) ? stub(code: 409) : stub(code: 200, success?: true, parsed_response: {"transcript" => transcript})
    end
    HTTParty.expects(:get).times(codes.size).with { |url, _options| url.end_with?("/transcript") }.returns(*responses)
  end

  def forbid_sleep
    Object.any_instance.stubs(:sleep).raises("slept in a worker")
  end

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
