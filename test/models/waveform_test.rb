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

    assert_not_predicate Waveform.new(voice_recording: @recording, samples_per_second: 8, data: [0.2]), :valid?
    assert_raises(ActiveRecord::RecordNotUnique) do
      Waveform.new(voice_recording: @recording, samples_per_second: 8, data: [0.2]).save!(validate: false)
    end
  end

  test "storing replaces a recording's peaks" do
    Waveform.store(@recording, {"samples_per_second" => 8, "data" => [0.1]})

    assert_no_difference -> { Waveform.count } do
      Waveform.store(@recording, {"samples_per_second" => 4, "data" => [0.2, 0.3]})
    end
    assert_equal [0.2, 0.3], @recording.reload.waveform.data
  end

  test "storing copes with another job inserting the same recording first" do
    Waveform.create!(voice_recording: @recording, samples_per_second: 8, data: [0.1])
    first_attempt = Waveform.new(voice_recording: @recording)
    first_attempt.stubs(:update!).raises(ActiveRecord::RecordNotUnique)
    Waveform.stubs(:find_or_initialize_by).returns(first_attempt)

    Waveform.store(@recording, {"samples_per_second" => 4, "data" => [0.5]})

    assert_equal [0.5], Waveform.find_by!(voice_recording: @recording).data
  end

  test "version changes even when peaks are rewritten within the same second" do
    travel_to Time.zone.local(2026, 12, 5, 9, 0, 0, 100), with_usec: true do
      @first = Waveform.create!(voice_recording: @recording, samples_per_second: 8, data: [0.1]).version
    end
    travel_to Time.zone.local(2026, 12, 5, 9, 0, 0, 900), with_usec: true do
      Waveform.store(@recording, {"samples_per_second" => 8, "data" => [0.2]})
    end

    assert_not_equal @first, Waveform.version_for(@recording)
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
