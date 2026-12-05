require "test_helper"

class WaveformTest < ActiveSupport::TestCase
  setup do
    @recording = voice_recordings(:one)
  end

  test "is valid with a rate and a list of peaks" do
    assert_predicate Waveform.new(voice_recording: @recording, samples_per_second: 8, data: [-0.5, 0.5]), :valid?
  end

  test "needs peaks that are numbers" do
    assert_not_predicate Waveform.new(voice_recording: @recording, samples_per_second: 8, data: []), :valid?
    assert_not_predicate Waveform.new(voice_recording: @recording, samples_per_second: 8, data: ["loud"]), :valid?
    assert_not_predicate Waveform.new(voice_recording: @recording, samples_per_second: 8, data: {"a" => 1}), :valid?
  end

  test "needs a positive whole rate" do
    assert_not_predicate Waveform.new(voice_recording: @recording, samples_per_second: 0, data: [0.1]), :valid?
    assert_not_predicate Waveform.new(voice_recording: @recording, samples_per_second: nil, data: [0.1]), :valid?
  end

  test "one waveform per recording" do
    Waveform.create!(voice_recording: @recording, samples_per_second: 8, data: [0.1])

    assert_raises(ActiveRecord::RecordNotUnique) do
      Waveform.create!(voice_recording: @recording, samples_per_second: 8, data: [0.2])
    end
  end

  test "version follows the last time the peaks were written" do
    assert_nil Waveform.version_for(@recording)

    waveform = Waveform.create!(voice_recording: @recording, samples_per_second: 8, data: [0.1])
    assert_equal waveform.version, Waveform.version_for(@recording)

    travel 1.minute do
      waveform.update!(data: [0.2])
      assert_equal waveform.reload.version, Waveform.version_for(@recording)
    end
  end

  test "goes with its recording" do
    Waveform.create!(voice_recording: @recording, samples_per_second: 8, data: [0.1])
    @recording.dictionary_entries.delete_all
    @recording.voice_recording_locations.delete_all

    assert_difference -> { Waveform.count }, -1 do
      @recording.destroy!
    end
  end
end
