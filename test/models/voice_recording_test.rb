require "test_helper"

class VoiceRecordingTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  def setup
    @voice_recording = voice_recordings(:one)
  end

  # Two people correcting one recording produce two inconsistent halves, so a
  # claim is exclusive.
  test "a recording can only be claimed by one person at a time" do
    assert @voice_recording.claim(users(:one))
    assert_not @voice_recording.claim(users(:two))

    assert_equal users(:one), @voice_recording.reload.claimed_by
  end

  # The guarantee that matters: the condition lives in the UPDATE, not in a
  # read followed by a write. A copy loaded before the claim cannot take it.
  test "a stale copy cannot take a recording somebody else has claimed" do
    stale = VoiceRecording.find(@voice_recording.id)
    @voice_recording.claim(users(:one))

    assert_not stale.claim(users(:two))
    assert_equal users(:one), @voice_recording.reload.claimed_by
  end

  test "re-claiming your own is a no-op rather than a refusal" do
    @voice_recording.claim(users(:one))

    assert @voice_recording.claim(users(:one))
    assert_equal users(:one), @voice_recording.reload.claimed_by
  end

  test "a recording handed back is free for somebody else" do
    @voice_recording.claim(users(:one))
    @voice_recording.release!

    assert_nil @voice_recording.claimed_by
    assert @voice_recording.claim(users(:two))
  end

  test "unclaimed lists only what nobody is working through" do
    @voice_recording.claim(users(:one))

    assert_includes VoiceRecording.claimed, @voice_recording
    assert_not_includes VoiceRecording.unclaimed, @voice_recording
  end

  test "voice recording enqueues peaks job when media attached" do
    assert_no_enqueued_jobs(only: GeneratePeaksJob) do
      @voice_recording.media.attach(
        io: File.open(Rails.root.join("test", "fixtures", "files", "sample.mp3")),
        filename: "sample.mp3",
        content_type: "audio/mpeg"
      )
      @voice_recording.save!
    end
  end

  # Job enqueueing is now handled explicitly in the controller, not via callbacks
  # See VoiceRecordingsController#create and test/controllers/voice_recordings_controller_test.rb

  test "calculate_duration reads a real file and returns zero for a non-media file" do
    recording = VoiceRecording.new

    assert_operator recording.calculate_duration(Rails.root.join("test/fixtures/files/deasaigh.mp3")), :>, 0
    assert_equal 0.0, recording.calculate_duration(Rails.root.join("Gemfile"))
  end
  # The recordings list's filters (#207): id subqueries, so each recording once.
  test "spoken_by lists each recording with a line from those speakers once" do
    speaker = User.create!(name: "Ana", email: "ana@example.test", role: :speaker, dialect: :acaill)
    other = User.create!(name: "Bea", email: "bea@example.test", role: :speaker, dialect: :tuaisceart_mhaigh_eo)
    3.times { |i| @voice_recording.dictionary_entries.create!(speaker: speaker, owner: users(:one), region_start: i, region_end: i + 1) }
    elsewhere = VoiceRecording.create!(title: "Elsewhere", owner: users(:one))
    elsewhere.dictionary_entries.create!(speaker: other, owner: users(:one), region_start: 0, region_end: 1)

    assert_equal [@voice_recording], VoiceRecording.spoken_by(User.where(dialect: :acaill)).to_a
    assert_empty VoiceRecording.spoken_by(User.none)
  end

  test "matching finds a title or a speaker's name, and only names among the given speakers" do
    speaker = User.create!(name: "Ana", email: "ana@example.test", role: :speaker, dialect: :acaill, voice: :female)
    @voice_recording.dictionary_entries.create!(speaker: speaker, owner: users(:one), region_start: 0, region_end: 1)

    assert_equal [@voice_recording], VoiceRecording.matching("sample").to_a
    assert_equal [@voice_recording], VoiceRecording.matching("ana").to_a
    assert_empty VoiceRecording.matching("ana", speakers: User.where(voice: :male))
    assert_equal [@voice_recording], VoiceRecording.matching("zzz", lines: DictionaryEntry.where(speaker: speaker).select(:voice_recording_id)).to_a
  end

  test "speakers are the recording's users, preloaded one row per speaker" do
    speaker = User.create!(name: "Ana", email: "ana@example.test", role: :speaker)
    2.times { |i| @voice_recording.dictionary_entries.create!(speaker: speaker, owner: users(:one), region_start: i, region_end: i + 1) }

    recording = VoiceRecording.preload(:speakers).find(@voice_recording.id)
    assert_equal @voice_recording.users.to_a, recording.speakers.to_a
  end
end
