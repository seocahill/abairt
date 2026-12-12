require "test_helper"

class RecordingProgressTest < ActiveSupport::TestCase
  setup do
    DictionaryEntry.delete_all
    VoiceRecording.update_all(dictionary_entries_count: 0)
    @busy = voice_recordings(:one)
    @done = voice_recordings(:two)
    line(@busy, users(:speaker))
    line(@busy, users(:temporary))
    line(@done, users(:speaker), confirmed: true)
  end

  def line(recording, speaker, confirmed: false)
    DictionaryEntry.create!(voice_recording: recording, speaker:, owner: users(:one),
      word_or_phrase: "líne", translation: "line", region_start: 1, region_end: 2,
      accuracy_status: (confirmed ? :confirmed : :unconfirmed))
  end

  test "counts lines, checked lines and unnamed voices per recording" do
    progress = RecordingProgress.new([@busy, @done])

    busy = progress.for(@busy)
    assert_equal [2, 0, 2, 1], [busy.lines, busy.checked, busy.unchecked, busy.unnamed]
    assert_equal 0, busy.percent

    done = progress.for(@done)
    assert_equal [1, 1, 100], [done.lines, done.checked, done.percent]
    assert done.done?
  end

  test "needs checking: only recordings with unchecked lines, the most first" do
    assert_equal [@busy], RecordingProgress.recordings("needs_checking").to_a
  end

  test "unnamed voices and all" do
    assert_equal [@busy], RecordingProgress.recordings("unnamed_speakers").to_a
    assert_includes RecordingProgress.recordings("all"), @done
  end

  test "searches titles" do
    assert_empty RecordingProgress.recordings("all", search: "no such title anywhere")
  end

  test "the whole corpus" do
    overall = RecordingProgress.overall
    assert_equal [3, 1, 33], [overall.lines, overall.checked, overall.percent]
  end

  test "the latest re-transcription of each recording" do
    older = TranscriptionRun.create!(voice_recording: @busy, requested_by: users(:admin), status: :failed, created_at: 2.hours.ago, finished_at: 1.hour.ago, error: "ABAIR timed out")
    newer = TranscriptionRun.create!(voice_recording: @busy, requested_by: users(:admin), status: :pending)

    assert_equal newer, RecordingProgress.new([@busy]).for(@busy).run
    refute_equal older, RecordingProgress.new([@busy]).for(@busy).run
  end
end
