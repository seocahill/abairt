require 'test_helper'

class ProcessDiarizationSegmentJobTest < ActiveJob::TestCase
  def setup
    @voice_recording = voice_recordings(:one)
    @segment_data = {
      'start' => 0.0,
      'end' => 5.0,
      'speaker' => 'SPEAKER_01'
    }
    @speaker_id = 'SPEAKER_01'
  end

  test "creates dictionary entry for segment" do
    # Mock the audio snippet creation to avoid actual audio processing
    DictionaryEntry.any_instance.expects(:create_audio_snippet)
    
    # Mock sleep to speed up test
    ProcessDiarizationSegmentJob.any_instance.expects(:sleep)
    
    assert_difference 'DictionaryEntry.count', 1 do
      ProcessDiarizationSegmentJob.perform_now(@voice_recording.id, @segment_data, @speaker_id)
    end
    
    entry = DictionaryEntry.last
    assert_equal @voice_recording, entry.voice_recording
    assert_equal @segment_data['start'], entry.region_start
    assert_equal @segment_data['end'], entry.region_end
    assert_equal "temporary", entry.speaker.role
  end

  test "skips creation when human entry overlaps" do
    # Create a human dictionary entry that overlaps (2.0-7.0 overlaps with 0.0-5.0)
    human_user = users(:one)
    DictionaryEntry.create!(
      voice_recording: @voice_recording,
      speaker: human_user,
      owner: @voice_recording.owner,
      region_start: 2.0,
      region_end: 7.0
    )
    
    # Mock sleep to speed up test
    ProcessDiarizationSegmentJob.any_instance.expects(:sleep)
    
    assert_no_difference 'DictionaryEntry.count' do
      ProcessDiarizationSegmentJob.perform_now(@voice_recording.id, @segment_data, @speaker_id)
    end
  end

  test "skips creation when human entry partially overlaps at start" do
    # Human entry 0.0-2.0 overlaps with machine segment 0.0-5.0
    human_user = users(:one)
    DictionaryEntry.create!(
      voice_recording: @voice_recording,
      speaker: human_user,
      owner: @voice_recording.owner,
      region_start: 0.0,
      region_end: 2.0
    )
    
    ProcessDiarizationSegmentJob.any_instance.expects(:sleep)
    
    assert_no_difference 'DictionaryEntry.count' do
      ProcessDiarizationSegmentJob.perform_now(@voice_recording.id, @segment_data, @speaker_id)
    end
  end

  test "skips creation when human entry partially overlaps at end" do
    # Human entry 4.0-8.0 overlaps with machine segment 0.0-5.0
    human_user = users(:one)
    DictionaryEntry.create!(
      voice_recording: @voice_recording,
      speaker: human_user,
      owner: @voice_recording.owner,
      region_start: 4.0,
      region_end: 8.0
    )
    
    ProcessDiarizationSegmentJob.any_instance.expects(:sleep)
    
    assert_no_difference 'DictionaryEntry.count' do
      ProcessDiarizationSegmentJob.perform_now(@voice_recording.id, @segment_data, @speaker_id)
    end
  end

  test "creates entry when human entries don't overlap" do
    # Human entry 10.0-15.0 doesn't overlap with machine segment 0.0-5.0
    human_user = users(:one)
    DictionaryEntry.create!(
      voice_recording: @voice_recording,
      speaker: human_user,
      owner: @voice_recording.owner,
      region_start: 10.0,
      region_end: 15.0
    )
    
    DictionaryEntry.any_instance.expects(:create_audio_snippet)
    ProcessDiarizationSegmentJob.any_instance.expects(:sleep)
    
    assert_difference 'DictionaryEntry.count', 1 do
      ProcessDiarizationSegmentJob.perform_now(@voice_recording.id, @segment_data, @speaker_id)
    end
  end

  test "creates entry when only temporary entries overlap" do
    # Create a temporary user entry that overlaps
    temp_user = User.create!(
      name: "temp_user",
      email: "temp@temporary.abairt",
      role: :temporary
    )
    
    DictionaryEntry.create!(
      voice_recording: @voice_recording,
      speaker: temp_user,
      owner: @voice_recording.owner,
      region_start: 2.0,
      region_end: 7.0
    )
    
    # Mock the audio snippet creation and sleep
    DictionaryEntry.any_instance.expects(:create_audio_snippet)
    ProcessDiarizationSegmentJob.any_instance.expects(:sleep)
    
    assert_difference 'DictionaryEntry.count', 1 do
      ProcessDiarizationSegmentJob.perform_now(@voice_recording.id, @segment_data, @speaker_id)
    end
  end

  test "creates temporary speaker user" do
    # Mock the audio snippet creation and sleep
    DictionaryEntry.any_instance.expects(:create_audio_snippet)
    ProcessDiarizationSegmentJob.any_instance.expects(:sleep)
    
    assert_difference 'User.count', 1 do
      ProcessDiarizationSegmentJob.perform_now(@voice_recording.id, @segment_data, @speaker_id)
    end
    
    temp_user = User.last
    assert_equal "temporary", temp_user.role
    assert_includes temp_user.email, 'temporary.abairt'
  end

  # #293: an abair.ie rate limit after the entry was created retries the job;
  # the retry finds the entry by its Fotheidil id instead of making another.
  test "a segment job retried after a rate limit doesn't create a duplicate entry" do
    segment = @segment_data.merge("fotheidil_id" => "seg-293")
    ProcessDiarizationSegmentJob.any_instance.stubs(:sleep)
    DictionaryEntry.any_instance.stubs(:create_audio_snippet).raises(Asr::AbairClient::RateLimited, "abair.ie API 429")

    assert_difference "DictionaryEntry.count", 1 do
      assert_enqueued_with(job: ProcessDiarizationSegmentJob) do
        ProcessDiarizationSegmentJob.perform_now(@voice_recording.id, segment, @speaker_id)
      end
      perform_enqueued_jobs(only: ProcessDiarizationSegmentJob)
    end

    assert_equal 1, DictionaryEntry.where(voice_recording: @voice_recording, region_id: "seg-293").count
  end

  # The pyannote path (DiarizationService): no Fotheidil id and no text, so
  # abair.ie is asked for the Irish after the entry is made.
  test "a pyannote segment retried after a rate limit carries on with its entry instead of making another" do
    segment = {"start" => 12.34, "end" => 15.67, "speaker" => "SPEAKER_02"}
    ProcessDiarizationSegmentJob.any_instance.stubs(:sleep)
    DictionaryEntry.any_instance.stubs(:create_audio_snippet).raises(Asr::AbairClient::RateLimited, "abair.ie API 429").then.returns(true)

    assert_difference "DictionaryEntry.count", 1 do
      assert_enqueued_with(job: ProcessDiarizationSegmentJob) do
        ProcessDiarizationSegmentJob.perform_now(@voice_recording.id, segment, "SPEAKER_02")
      end
      perform_enqueued_jobs(only: ProcessDiarizationSegmentJob)
    end

    assert_equal 1, DictionaryEntry.where(voice_recording: @voice_recording, region_start: 12.34, region_end: 15.67).count
  end

  test "only a line still without its Irish is carried on; a finished one is left as before" do
    ProcessDiarizationSegmentJob.any_instance.stubs(:sleep)
    DictionaryEntry.any_instance.stubs(:create_audio_snippet).returns(true)
    ProcessDiarizationSegmentJob.perform_now(@voice_recording.id, @segment_data, @speaker_id)
    DictionaryEntry.last.update_columns(word_or_phrase: "already transcribed")

    assert_difference("DictionaryEntry.count", 1) do
      ProcessDiarizationSegmentJob.perform_now(@voice_recording.id, @segment_data, @speaker_id)
    end
  end
end
