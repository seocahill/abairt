require "test_helper"

class GeneratePeaksJobTest < ActiveJob::TestCase
  test "stores peaks in the recording's waveform" do
    recording = voice_recordings(:one)
    recording.media.attach(io: file_fixture("sample.mp3").open, filename: "sample.mp3", content_type: "audio/mpeg")

    GeneratePeaksJob.perform_now(recording.id)

    waveform = recording.reload.waveform
    assert_equal 8, waveform.samples_per_second
    assert_predicate waveform.data, :any?
  end

  test "regenerating replaces the waveform rather than adding one" do
    recording = voice_recordings(:one)
    recording.media.attach(io: file_fixture("sample.mp3").open, filename: "sample.mp3", content_type: "audio/mpeg")
    Waveform.create!(voice_recording: recording, samples_per_second: 4, data: [0.9])

    assert_no_difference -> { Waveform.count } do
      GeneratePeaksJob.perform_now(recording.id)
    end

    assert_equal 8, recording.reload.waveform.samples_per_second
  end

  test "does nothing for a recording without media" do
    recording = voice_recordings(:one)
    recording.media.purge

    assert_nil recording.generate_peaks
    assert_nil recording.reload.waveform
  end
end
