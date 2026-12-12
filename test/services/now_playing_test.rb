require "test_helper"

class NowPlayingTest < ActiveSupport::TestCase
  setup do
    @recording = voice_recordings(:one)
    @recording.dictionary_entries.destroy_all
  end

  def line(text, start, confirmed: false)
    DictionaryEntry.create!(voice_recording: @recording, speaker: users(:one), owner: users(:one),
      word_or_phrase: text, translation: "#{text} (en)", region_start: start, region_end: start + 1,
      accuracy_status: (confirmed ? :confirmed : :unconfirmed))
  end

  test "picks one of the recordings it is given, with a line to open at" do
    line("an chéad líne", 1)

    pick = NowPlaying.pick(VoiceRecording.where(id: @recording.id))

    assert_equal @recording, pick.recording
    assert_equal "an chéad líne", pick.line.word_or_phrase
    assert_in_delta 1.0, pick.seconds
  end

  test "prefers a line a native speaker has checked" do
    line("líne gan seiceáil", 1)
    line("líne seiceáilte", 5, confirmed: true)

    assert_equal "líne seiceáilte", NowPlaying.pick(VoiceRecording.where(id: @recording.id)).line.word_or_phrase
  end

  test "nothing when there is nothing to play or no line to show" do
    assert_nil NowPlaying.pick(VoiceRecording.none)
    assert_nil NowPlaying.pick(VoiceRecording.where(id: @recording.id))
  end
end
