require "test_helper"

class RecordingPipelineTest < ActiveSupport::TestCase
  setup do
    @waiting = voice_recordings(:one) # media, no lines, never sent
    @completed = voice_recordings(:two)
    @now = Time.zone.parse("2026-12-21 10:00")
  end

  def recording(title, media: true, **attributes)
    VoiceRecording.create!(title:, owner: users(:one), **attributes).tap do |rec|
      rec.media.attach(io: StringIO.new("fake audio"), filename: "#{title.parameterize}.mp3", content_type: "audio/mpeg") if media
    end
  end

  def row(rec) = RecordingPipeline.new([rec], now: @now).for(rec.reload)

  test "lists recordings in flight or failed, newest first, and leaves out completed and skipped ones" do
    failed = recording("Failed", diarization_status: "failed", created_at: 1.hour.ago)
    importing = recording("Importing", media: false, import_status: "processing")
    skipped = recording("Skipped", import_status: "skipped")
    skipped_failed = recording("Skipped 2", import_status: "skipped", diarization_status: "failed")
    old = recording("Old", diarization_status: nil, dictionary_entries_count: 3)
    finished = recording("Finished", diarization_status: "completed")
    no_media = recording("No media", media: false)

    @waiting.update_columns(created_at: 1.day.ago)

    listed = RecordingPipeline.recordings.to_a

    assert_equal [importing, failed, @waiting], listed
    [@completed, skipped, skipped_failed, old, finished, no_media].each { |rec| refute_includes listed, rec, rec.title }
  end

  test "searches titles" do
    assert_empty RecordingPipeline.recordings(search: "no such title anywhere")
    assert_equal [@waiting], RecordingPipeline.recordings(search: @waiting.title).to_a
  end

  test "failed: a failed transcription or import" do
    failed = recording("Failed", diarization_status: "failed")
    import_failed = recording("Import failed", media: false, import_status: "failed")

    assert_equal [import_failed, failed].sort_by(&:id), RecordingPipeline.failed.to_a.sort_by(&:id)
  end

  test "failed, with the error and when it failed" do
    rec = recording("Failed")
    rec.transcription_failed!("Abair API 503: Service Unavailable")

    result = row(rec)
    assert_equal :failed, result.stage
    assert_equal "Abair API 503: Service Unavailable", result.error
    assert_in_delta Time.current, result.failed_at, 5
    assert result.retryable?
  end

  test "failed before errors were kept: no error, no time" do
    result = row(recording("Failed", diarization_status: "failed"))
    assert_equal [:failed, nil, nil], [result.stage, result.error, result.failed_at]
  end

  test "importing" do
    assert_equal :importing, row(recording("Importing", media: false, import_status: "pending")).stage
  end

  test "waiting to start: media and nothing sent yet" do
    result = row(@waiting)
    assert_equal [:waiting, nil, nil], [result.stage, result.detail, result.job_id]
    assert result.retryable?
  end

  test "transcribing, with the minutes since abair.ie got the audio" do
    rec = recording("Transcribing", diarization_status: "processing", diarization_data: {fotheidil_video_id: "4471", submitted_at: (@now - 12.minutes).iso8601})

    result = row(rec)
    assert_equal [:transcribing, "12 min", "4471"], [result.stage, result.detail, result.job_id]
    refute result.retryable?
  end

  test "transcribing for hours or days" do
    hours = recording("Hours", diarization_status: "processing", diarization_data: {fotheidil_video_id: "1", submitted_at: (@now - 3.hours).iso8601})
    days = recording("Days", diarization_status: "processing", diarization_data: {fotheidil_video_id: "2", submitted_at: (@now - 3.days).iso8601})

    assert_equal "3 h", row(hours).detail
    assert_equal "3 days", row(days).detail
  end

  test "transcribing, submitted before the time was kept" do
    rec = recording("Transcribing", diarization_status: "processing", diarization_data: {fotheidil_video_id: "4471"})
    assert_equal [:transcribing, nil], [row(rec).stage, row(rec).detail]
  end

  test "making lines, x of the segments" do
    segments = Array.new(730) { |i| {"startTimeSeconds" => i, "endTimeSeconds" => i + 1} }
    rec = recording("Lines", diarization_status: "processing", dictionary_entries_count: 412,
      diarization_data: {fotheidil_video_id: "4470", segments:})

    result = row(rec)
    assert_equal [:making_lines, "412 of 730"], [result.stage, result.detail]
    refute result.retryable?
  end

  test "queued: a ProcessFotheidilVideoJob not yet finished for it, so no Try again now" do
    failed = recording("Failed", diarization_status: "failed")
    other = recording("Other", diarization_status: "failed")
    SolidQueue::Job.create!(class_name: "ProcessFotheidilVideoJob", queue_name: "default", arguments: {"job_class" => "ProcessFotheidilVideoJob", "arguments" => [failed.id, nil]})
    SolidQueue::Job.create!(class_name: "ProcessFotheidilVideoJob", queue_name: "default", arguments: {"arguments" => [other.id, nil]}, finished_at: Time.current)

    pipeline = RecordingPipeline.new([failed, other])
    assert pipeline.for(failed).queued
    refute pipeline.for(failed).retryable?
    refute pipeline.for(other).queued
    assert pipeline.for(other).retryable?
  ensure
    SolidQueue::Job.delete_all
  end

  test "the same queries for one recording as for thirty" do
    30.times { |i| recording("Recording #{i}", diarization_status: "failed", diarization_data: {last_error: "Abair API 503", failed_at: Time.current.iso8601, fotheidil_video_id: i.to_s}) }

    # The queue database opens its test transaction on first use; do that
    # outside the count.
    SolidQueue::Job.exists?

    assert_queries_count(3) { stages_of(RecordingPipeline.recordings.limit(1)) }
    assert_queries_count(3) { stages_of(RecordingPipeline.recordings.limit(30)) }
  end

  def stages_of(scope)
    recordings = scope.includes(:media_attachment).to_a
    pipeline = RecordingPipeline.new(recordings)
    recordings.each { |rec| [pipeline.for(rec).stage, rec.media.attached?] }
  end

  test "abair.ie key status, kept for ten minutes" do
    with_memory_cache do
      api = mock("api")
      api.expects(:key_status).with(timeout: RecordingPipeline::ABAIR_KEY_TIMEOUT).once.returns({"tier" => "basic", "status" => "active", "tokens_left" => 499987})
      Fotheidil::ApiService.stubs(:new).returns(api)

      assert_equal "basic", RecordingPipeline.abair_key["tier"]
      assert_equal 499987, RecordingPipeline.abair_key["tokens_left"]
    end
  end

  test "abair.ie unreachable: nil, kept for a minute, then asked again" do
    with_memory_cache do
      api = mock("api")
      api.expects(:key_status).twice.raises(Fotheidil::ApiService::Error, "Abair API 403: No active Billing-Key")
      Fotheidil::ApiService.stubs(:new).returns(api)

      assert_nil RecordingPipeline.abair_key
      assert_nil RecordingPipeline.abair_key
      travel 2.minutes do
        assert_nil RecordingPipeline.abair_key
      end
    end
  end

  test "any other failure, or an answer that isn't a hash: nil" do
    with_memory_cache do
      Fotheidil::ApiService.any_instance.stubs(:key_status).raises(JSON::ParserError, "unexpected token")
      assert_nil RecordingPipeline.abair_key
    end
    with_memory_cache do
      Fotheidil::ApiService.any_instance.stubs(:key_status).returns("<html>maintenance</html>")
      assert_nil RecordingPipeline.abair_key
    end
  end

  test "abair.ie timing out: nil" do
    with_memory_cache do
      Fotheidil::ApiService.any_instance.stubs(:key_status).raises(Net::ReadTimeout)
      assert_nil RecordingPipeline.abair_key
    end
  end

  test "next automatic try: when the fixer next runs, nil when it isn't scheduled" do
    assert_nil RecordingPipeline.next_automatic_try

    SolidQueue::RecurringTask.create!(key: "fotheidil_fixer", class_name: "FotheidilFixerJob", schedule: "every 6 hours", queue_name: "default")
    next_try = RecordingPipeline.next_automatic_try
    assert next_try.future?
    assert_operator next_try, :<=, 6.hours.from_now
  ensure
    SolidQueue::RecurringTask.where(key: "fotheidil_fixer").delete_all
  end

  def with_memory_cache
    original = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    yield
  ensure
    Rails.cache = original
  end
end
