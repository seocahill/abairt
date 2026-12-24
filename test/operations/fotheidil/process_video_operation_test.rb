# frozen_string_literal: true

require "test_helper"

module Fotheidil
  class ProcessVideoOperationTest < ActiveSupport::TestCase
    setup do
      @owner = users(:one)
      @voice_recording = VoiceRecording.create!(
        owner: @owner,
        source: "fotheidil",
        name: "Séamas Deasaí Béal Easa"
      )
      # Attach a dummy media file
      @voice_recording.media.attach(
        io: File.open(Rails.root.join("test/fixtures/files/deasaigh.mp3")),
        filename: "deasaigh.mp3"
      )

      # Stub duration calculation - it shells out to ffprobe, which isn't available
      # in CI (returns nil there and previously crashed the operation).
      VoiceRecording.any_instance.stubs(:calculate_duration).returns(120.0)
    end

    teardown do
      @voice_recording&.destroy
    end

    test "fails when voice recording is nil" do
      result = ProcessVideoOperation.call(voice_recording: nil)

      assert_not result.success?
      assert_equal "Voice recording is required", result[:error]
    end

    test "fails when voice recording has no media" do
      vr = VoiceRecording.create!(owner: @owner, source: "fotheidil")

      result = ProcessVideoOperation.call(voice_recording: vr)

      assert_not result.success?
      assert_equal "Voice recording must have media attached", result[:error]

      vr.destroy
    end

    test "skips if already completed" do
      @voice_recording.update!(
        segments: [{"id" => "1", "text" => "test", "speaker" => "S1", "startTimeSeconds" => 0, "endTimeSeconds" => 1}]
      )
      DictionaryEntry.create!(
        voice_recording: @voice_recording,
        owner: @owner,
        speaker: @owner,
        region_start: 0,
        region_end: 1,
        word_or_phrase: "test"
      )

      result = ProcessVideoOperation.call(voice_recording: @voice_recording)

      assert_not result.success?
      assert_equal "Already completed", result[:error]
    end

    test "prepare_audio_track creates audio_track for mp3 media" do
      refute @voice_recording.audio_track.attached?

      # Stop pipeline after prepare_audio_track by failing authenticate
      ProcessVideoOperation.any_instance.stubs(:determine_video_source).returns(false)

      ProcessVideoOperation.call(voice_recording: @voice_recording)

      assert @voice_recording.reload.audio_track.attached?
    end

    test "prepare_audio_track skips if audio_track already attached" do
      @voice_recording.audio_track.attach(
        io: File.open(Rails.root.join("test/fixtures/files/deasaigh.mp3")),
        filename: "deasaigh.mp3",
        content_type: "audio/mpeg"
      )
      original_blob_id = @voice_recording.audio_track.blob.id

      ProcessVideoOperation.any_instance.stubs(:determine_video_source).returns(false)

      ProcessVideoOperation.call(voice_recording: @voice_recording)

      assert_equal original_blob_id, @voice_recording.reload.audio_track.blob.id
    end

    test "prepare_audio_track skips for non-mp3 media" do
      @voice_recording.media.attach(
        io: StringIO.new("dummy"),
        filename: "test.wav",
        content_type: "audio/wav"
      )

      ProcessVideoOperation.any_instance.stubs(:determine_video_source).returns(false)

      ProcessVideoOperation.call(voice_recording: @voice_recording)

      refute @voice_recording.reload.audio_track.attached?
    end

    test "prepare_audio_track fails and marks recording failed if ffmpeg fails" do
      ProcessVideoOperation.any_instance.stubs(:system).returns(false)

      result = ProcessVideoOperation.call(voice_recording: @voice_recording)

      assert_not result.success?
      assert_includes result[:error], "downsampling failed"
      assert_equal "failed", @voice_recording.reload.diarization_status
    end

    test "successfully submits and processes new media" do
      ProcessVideoOperation.any_instance.stubs(:prepare_audio_track).returns(true)

      segments = [
        {"id" => "0001", "text" => "Uploaded test", "speaker" => "SPEAKER_00", "startTimeSeconds" => 0.5, "endTimeSeconds" => 2.5}
      ]

      api_service = mock("api_service")
      api_service.stubs(:submit).returns(9999)
      api_service.stubs(:transcript).returns(segments)

      create_speaker_entries_service = mock("create_speaker_entries_service")
      create_speaker_entries_service.stubs(:call)

      Fotheidil::ApiService.stubs(:new).returns(api_service)
      Fotheidil::CreateSpeakerEntriesService.stubs(:new).returns(create_speaker_entries_service)

      # Mock wait and post-process steps
      ProcessVideoOperation.any_instance.stubs(:wait_for_entries).returns(true)
      ProcessVideoOperation.any_instance.stubs(:post_process_entries).returns(true)
      ProcessVideoOperation.any_instance.stubs(:publish).returns(true)

      # Call without video_id to trigger submission
      result = ProcessVideoOperation.call(voice_recording: @voice_recording)

      assert result.success?, "Operation should succeed. Error: #{result[:error]}"
      assert_equal "9999", @voice_recording.reload.fotheidil_video_id
      assert_equal 1, @voice_recording.segments.count
    end

    test "submits a unique file name so the api does not reject a duplicate" do
      ProcessVideoOperation.any_instance.stubs(:prepare_audio_track).returns(true)

      api_service = mock("api_service")
      api_service.expects(:submit).with do |_path, file_name:|
        file_name.start_with?("deasaigh-") && file_name.end_with?(".mp3")
      end.returns(9999)
      Fotheidil::ApiService.stubs(:new).returns(api_service)

      # Halt once the submission has happened
      ProcessVideoOperation.any_instance.stubs(:wait_for_transcription).returns(false)

      ProcessVideoOperation.call(voice_recording: @voice_recording)
    end

    test "successfully processes with existing video_id" do
      ProcessVideoOperation.any_instance.stubs(:prepare_audio_track).returns(true)

      segments = [
        {"id" => "0001", "text" => "Test 1", "speaker" => "SPEAKER_00", "startTimeSeconds" => 0.5, "endTimeSeconds" => 2.5},
        {"id" => "0002", "text" => "Test 2", "speaker" => "SPEAKER_01", "startTimeSeconds" => 3.0, "endTimeSeconds" => 5.0}
      ]

      api_service = mock("api_service")
      api_service.stubs(:transcript).returns(segments)

      create_speaker_entries_service = mock("create_speaker_entries_service")
      create_speaker_entries_service.stubs(:call)

      Fotheidil::ApiService.stubs(:new).returns(api_service)
      Fotheidil::CreateSpeakerEntriesService.stubs(:new).returns(create_speaker_entries_service)

      # Mock the wait and post-process steps
      ProcessVideoOperation.any_instance.stubs(:wait_for_entries).returns(true)
      ProcessVideoOperation.any_instance.stubs(:post_process_entries).returns(true)
      ProcessVideoOperation.any_instance.stubs(:publish).returns(true)

      result = ProcessVideoOperation.call(
        voice_recording: @voice_recording,
        fotheidil_video_id: "1141"
      )

      assert result.success?, "Operation should succeed. Error: #{result[:error]}"
      assert_equal "1141", @voice_recording.reload.fotheidil_video_id
      assert_equal 2, @voice_recording.segments.count
      assert_equal "processing", @voice_recording.diarization_status
    end

    # Why the old retranscribe button doesn't run the model again (#133): given
    # a job id, nothing is submitted and the old transcript is fetched.
    test "an existing video id re-fetches that job's transcript without submitting the audio" do
      ProcessVideoOperation.any_instance.stubs(:prepare_audio_track).returns(true)

      api_service = mock("api_service")
      api_service.expects(:submit).never
      api_service.expects(:transcript).with("1141").returns([])
      Fotheidil::ApiService.stubs(:new).returns(api_service)

      ProcessVideoOperation.call(voice_recording: @voice_recording, fotheidil_video_id: "1141")
    end

    test "marks as failed when the api rejects the key" do
      ProcessVideoOperation.any_instance.stubs(:prepare_audio_track).returns(true)

      api_service = mock("api_service")
      api_service.stubs(:transcript).raises(Fotheidil::ApiService::Error, "Abair API 401: Unauthorized")
      Fotheidil::ApiService.stubs(:new).returns(api_service)

      result = ProcessVideoOperation.call(
        voice_recording: @voice_recording,
        fotheidil_video_id: "1141"
      )

      assert_not result.success?
      assert_includes result[:error], "401"
      assert_equal "failed", @voice_recording.reload.diarization_status
    end

    test "marks as failed when the transcription comes back empty" do
      ProcessVideoOperation.any_instance.stubs(:prepare_audio_track).returns(true)

      api_service = mock("api_service")
      api_service.stubs(:transcript).returns([])
      Fotheidil::ApiService.stubs(:new).returns(api_service)

      result = ProcessVideoOperation.call(
        voice_recording: @voice_recording,
        fotheidil_video_id: "1141"
      )

      assert_not result.success?
      assert_equal "No segments found", result[:error]
      @voice_recording.reload
      assert_equal "failed", @voice_recording.diarization_status
      assert_equal "No segments found", @voice_recording.last_error
      assert_in_delta Time.current, Time.iso8601(@voice_recording.failed_at), 5.seconds
    end

    test "a long error is kept to 500 characters" do
      ProcessVideoOperation.any_instance.stubs(:prepare_audio_track).returns(true)
      api_service = mock("api_service")
      api_service.stubs(:transcript).raises(Fotheidil::ApiService::Error, "x" * 2000)
      Fotheidil::ApiService.stubs(:new).returns(api_service)

      ProcessVideoOperation.call(voice_recording: @voice_recording, fotheidil_video_id: "1141")

      assert_equal 500, @voice_recording.reload.last_error.length
    end

    test "a later successful run clears the last error" do
      @voice_recording.update!(diarization_status: "failed", last_error: "No segments found", failed_at: 1.day.ago.iso8601)
      ProcessVideoOperation.any_instance.stubs(:prepare_audio_track).returns(true)
      api_service = mock("api_service")
      api_service.stubs(:transcript).returns([
        {"id" => "0001", "text" => "Test 1", "speaker" => "SPEAKER_00", "startTimeSeconds" => 0.5, "endTimeSeconds" => 2.5}
      ])
      Fotheidil::ApiService.stubs(:new).returns(api_service)
      Fotheidil::CreateSpeakerEntriesService.stubs(:new).returns(stub(call: true))
      ProcessVideoOperation.any_instance.stubs(:wait_for_entries).returns(true)

      result = ProcessVideoOperation.call(voice_recording: @voice_recording, fotheidil_video_id: "1141")

      assert result.success?, result[:error]
      @voice_recording.reload
      assert_equal "completed", @voice_recording.diarization_status
      assert_nil @voice_recording.last_error
      assert_nil @voice_recording.failed_at
    end

    # #293: the job retries these, so the operation must not swallow them.
    test "a network error while waiting is raised for the job to retry, not a failed step" do
      ProcessVideoOperation.any_instance.stubs(:prepare_audio_track).returns(true)
      api_service = mock("api_service")
      api_service.stubs(:transcript).raises(Fotheidil::ApiService::TransientError, "Abair API 503: Service Unavailable")
      Fotheidil::ApiService.stubs(:new).returns(api_service)

      assert_raises(Fotheidil::ApiService::TransientError) do
        ProcessVideoOperation.call(voice_recording: @voice_recording, fotheidil_video_id: "1141")
      end

      assert_not_equal "failed", @voice_recording.reload.diarization_status
      assert_nil @voice_recording.last_error
    end

    test "a dropped connection on submission is raised for the job to retry" do
      ProcessVideoOperation.any_instance.stubs(:prepare_audio_track).returns(true)
      Fotheidil::MediaSubmissionService.any_instance.stubs(:call).raises(Errno::ECONNRESET)

      assert_raises(Errno::ECONNRESET) { ProcessVideoOperation.call(voice_recording: @voice_recording) }
      assert_not_equal "failed", @voice_recording.reload.diarization_status
    end

    test "drops segments that are missing timings" do
      ProcessVideoOperation.any_instance.stubs(:prepare_audio_track).returns(true)

      api_service = mock("api_service")
      api_service.stubs(:transcript).returns([
        {"id" => "0001", "text" => "Good", "speaker" => "SPEAKER_00", "startTimeSeconds" => 0.5, "endTimeSeconds" => 2.5},
        {"id" => "0002", "text" => "No timings", "speaker" => "SPEAKER_00"}
      ])
      Fotheidil::ApiService.stubs(:new).returns(api_service)

      create_speaker_entries_service = mock("create_speaker_entries_service")
      create_speaker_entries_service.stubs(:call)
      Fotheidil::CreateSpeakerEntriesService.stubs(:new).returns(create_speaker_entries_service)

      ProcessVideoOperation.any_instance.stubs(:wait_for_entries).returns(true)
      ProcessVideoOperation.any_instance.stubs(:publish).returns(true)

      ProcessVideoOperation.call(
        voice_recording: @voice_recording,
        fotheidil_video_id: "1141"
      )

      assert_equal 1, @voice_recording.reload.segments.count
    end

    # #294
    test "without wait: it still blocks until the transcript and the lines are done, as on the console" do
      ProcessVideoOperation.any_instance.stubs(:prepare_audio_track).returns(true)
      ProcessVideoOperation.any_instance.expects(:sleep).with(0).twice
      ProcessVideoOperation.any_instance.expects(:sleep).with(5).once
      api_service = mock("api_service")
      api_service.expects(:transcript).with("1141").times(3).returns(nil, nil, [segment])
      Fotheidil::ApiService.stubs(:new).returns(api_service)
      # The lines appear after the first look
      @voice_recording.stubs(:dictionary_entries_count).returns(0, 1)

      result = ProcessVideoOperation.call(voice_recording: @voice_recording, fotheidil_video_id: "1141", interval: 0)

      assert result.success?, result[:error]
      assert_equal "completed", @voice_recording.reload.diarization_status
    end

    test "with wait: false a transcript still being made ends pending, keeping the job id and when it was submitted" do
      ProcessVideoOperation.any_instance.stubs(:prepare_audio_track).returns(true)
      Object.any_instance.stubs(:sleep).raises("slept in a worker")
      api_service = mock("api_service")
      api_service.expects(:submit).once.returns(9999)
      api_service.expects(:transcript).with("9999").returns(nil)
      Fotheidil::ApiService.stubs(:new).returns(api_service)

      freeze_time do
        result = ProcessVideoOperation.call(voice_recording: @voice_recording, wait: false)

        assert_equal :pending, result.terminus.to_h[:semantic]
        @voice_recording.reload
        assert_equal "9999", @voice_recording.fotheidil_video_id
        assert_equal Time.current.iso8601, @voice_recording.submitted_at
        assert_equal "processing", @voice_recording.diarization_status
        assert_nil @voice_recording.last_error
      end
    end

    test "with wait: false, lines still being made end pending without fetching the transcript again" do
      @voice_recording.update!(fotheidil_video_id: "1141", diarization_status: "processing", submitted_at: 20.minutes.ago.iso8601,
        lines_queued_at: 1.minute.ago.iso8601, segments: [segment])
      Fotheidil::ApiService.expects(:new).never
      Fotheidil::CreateSpeakerEntriesService.expects(:new).never

      result = ProcessVideoOperation.call(voice_recording: @voice_recording, wait: false)

      assert_equal :pending, result.terminus.to_h[:semantic]
    end

    test "a failed recording whose lines were queued is run in full again" do
      @voice_recording.update!(fotheidil_video_id: "1141", diarization_status: "failed", submitted_at: 2.hours.ago.iso8601,
        lines_queued_at: 2.hours.ago.iso8601, segments: [segment])
      ProcessVideoOperation.any_instance.stubs(:prepare_audio_track).returns(true)
      Fotheidil::ApiService.stubs(:new).returns(stub(transcript: [segment]))
      Fotheidil::CreateSpeakerEntriesService.expects(:new).returns(stub(call: true))

      freeze_time do
        result = ProcessVideoOperation.call(voice_recording: @voice_recording, wait: false)

        assert_equal :pending, result.terminus.to_h[:semantic]
        @voice_recording.reload
        assert_equal Time.current.iso8601, @voice_recording.lines_queued_at
        assert_equal "processing", @voice_recording.diarization_status
      end
    end

    test "a check stopped after saving the transcript but before queueing the lines queues them next time" do
      @voice_recording.update!(fotheidil_video_id: "1141", diarization_status: "processing", submitted_at: 20.minutes.ago.iso8601,
        segments: [segment], lines_queued_at: nil)
      ProcessVideoOperation.any_instance.stubs(:prepare_audio_track).returns(true)
      Fotheidil::ApiService.stubs(:new).returns(stub(transcript: [segment]))
      Fotheidil::CreateSpeakerEntriesService.expects(:new).returns(stub(call: true))

      result = ProcessVideoOperation.call(voice_recording: @voice_recording, wait: false)

      assert_equal :pending, result.terminus.to_h[:semantic]
      assert_predicate @voice_recording.reload.lines_queued_at, :present?
    end

    test "an empty transcript lets the job go" do
      @voice_recording.update!(fotheidil_video_id: "1141", diarization_status: "processing", submitted_at: 5.minutes.ago.iso8601)
      ProcessVideoOperation.any_instance.stubs(:prepare_audio_track).returns(true)
      Fotheidil::ApiService.stubs(:new).returns(stub(transcript: []))

      ProcessVideoOperation.call(voice_recording: @voice_recording, wait: false)

      @voice_recording.reload
      assert_equal "No segments found", @voice_recording.last_error
      assert_nil @voice_recording.fotheidil_video_id
    end

    test "an id typed in for another job replaces the stored one and starts its clock" do
      @voice_recording.update!(fotheidil_video_id: "1141", submitted_at: 3.hours.ago.iso8601)
      ProcessVideoOperation.any_instance.stubs(:prepare_audio_track).returns(true)
      Fotheidil::ApiService.stubs(:new).returns(stub(transcript: nil))

      freeze_time do
        result = ProcessVideoOperation.call(voice_recording: @voice_recording, fotheidil_video_id: "2222", wait: false)

        assert_equal :pending, result.terminus.to_h[:semantic]
        assert_equal "2222", @voice_recording.reload.fotheidil_video_id
        assert_equal Time.current.iso8601, @voice_recording.submitted_at
        assert_equal "processing", @voice_recording.diarization_status
      end
    end

    test "a completed recording's stored id is not reused: the audio is submitted again" do
      @voice_recording.update!(fotheidil_video_id: "1141", diarization_status: "completed")
      ProcessVideoOperation.any_instance.stubs(:prepare_audio_track).returns(true)
      api_service = mock("api_service")
      api_service.expects(:submit).once.returns(9999)
      api_service.stubs(:transcript).returns(nil)
      Fotheidil::ApiService.stubs(:new).returns(api_service)

      ProcessVideoOperation.call(voice_recording: @voice_recording, wait: false)

      assert_equal "9999", @voice_recording.reload.fotheidil_video_id
    end

    private

    def segment
      {"id" => "0001", "text" => "Test 1", "speaker" => "SPEAKER_00", "startTimeSeconds" => 0.5, "endTimeSeconds" => 2.5}
    end
  end
end
