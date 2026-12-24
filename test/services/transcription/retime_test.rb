require "test_helper"

# Proposing, accepting and undoing new times for a line that has times
# already (ProposeRetime, AcceptRetime, RevertRetime, PublishTiming). Clips
# are cut with the real ffmpeg from a 60 second recording.
class Transcription::RetimeTest < ActiveSupport::TestCase
  setup do
    @admin = users(:admin)
    @recording = voice_recordings(:two)
    @recording.dictionary_entries.destroy_all
    @recording.update!(duration_seconds: 60.012)
    @recording.media.attach(io: File.open(file_fixture("test-recording.mp3")), filename: "test-recording.mp3", content_type: "audio/mpeg")
    @entry = timed_entry("a displaced line", 9.1, 13.8)
  end

  def timed_entry(text, from, to, **attrs)
    entry = DictionaryEntry.create!({voice_recording: @recording, owner: users(:two), speaker: users(:four), translator: users(:two),
                                     word_or_phrase: text, translation: "its translation", notes: "a note", region_start: from, region_end: to}.merge(attrs))
    entry.media.attach(io: File.open(file_fixture("sample.mp3")), filename: "#{entry.id}.mp3", content_type: "audio/mpeg")
    entry.entry_notes.create!(user: @admin, body: "research note")
    entry
  end

  def propose(entry = @entry, from: 12.5, to: 17.25, expected: [entry.region_start.to_f, entry.region_end.to_f], by: @admin, evidence: "The words start at 12.5s")
    service = Transcription::ProposeRetime.new(entry, by:, expected_start: expected.first, expected_end: expected.last,
      region_start: from, region_end: to, evidence:)
    [service.call, service]
  end

  def snapshot(entry)
    entry.reload
    [entry.region_start.to_f, entry.region_end.to_f, entry.media.blob&.id, entry.word_or_phrase, entry.translation,
      entry.speaker_id, entry.translator_id, entry.notes, entry.accuracy_status, entry.entry_notes.count]
  end

  def candidate_for(entry = @entry)
    entry.transcription_candidates.retime.sole
  end

  # Proposing

  test "proposing leaves the line exactly as it was" do
    before = snapshot(@entry)
    service = nil

    assert_no_difference -> { PaperTrail::Version.count } do
      ok, service = propose
      assert ok, service.error
    end

    assert_equal before, snapshot(@entry)
    candidate = service.candidate
    assert candidate.pending?
    assert candidate.transcription_run.assistant?
    assert_equal [12.5, 17.25, 9.1, 13.8], [candidate.region_start, candidate.region_end, candidate.previous_region_start, candidate.previous_region_end].map(&:to_f)
    assert_equal "The words start at 12.5s", candidate.evidence
  end

  test "a second proposal for a line still waiting replaces the first" do
    propose
    propose(from: 12.0, to: 17.0)

    assert_equal [12.0, 17.0], [candidate_for.region_start.to_f, candidate_for.region_end.to_f]
  end

  test "times that are backwards, negative, past the end or not numbers are refused" do
    [[17.0, 12.0], [-1.0, 3.0], [55.0, 61.0], [Float::NAN, 3.0], [1.0, Float::INFINITY], ["1", 3.0]].each do |from, to|
      ok, service = propose(from:, to:)
      assert_not ok, "#{from}..#{to} was accepted"
      assert service.error.present?
    end
    assert_empty @entry.transcription_candidates
  end

  test "a recording whose length is unknown can't be checked, so nothing is proposed" do
    @recording.update!(duration_seconds: 0)
    ok, service = propose

    assert_not ok
    assert_match(/length is unknown/, service.error)
  end

  test "times read before the line changed are refused" do
    ok, service = propose(expected: [8.0, 13.8])

    assert_not ok
    assert_match(/changed since you read them: they are now 9.1–13.8/, service.error)
  end

  test "a confirmed line is refused until it is deconfirmed" do
    @entry.update!(accuracy_status: :confirmed)
    ok, service = propose

    assert_not ok
    assert_match(/Deconfirm it first \(set_entry_accuracy/, service.error)
    assert_empty @entry.transcription_candidates
  end

  test "a proposal without evidence, or the same as the current times, is refused" do
    assert_not propose(evidence: " ").first
    assert_not propose(from: 9.1, to: 13.8).first
  end

  test "only an admin can propose" do
    assert_raises(Pundit::NotAuthorizedError) { propose(by: users(:two)) }
    assert_empty @entry.transcription_candidates
  end

  # Accepting

  test "accepting publishes the new times and a clip cut for them together" do
    propose
    old_clip = @entry.media.blob

    assert Transcription::AcceptRetime.call(candidate_for, by: @admin)

    @entry.reload
    assert_equal [12.5, 17.25], [@entry.region_start.to_f, @entry.region_end.to_f]
    assert_not_equal old_clip.id, @entry.media.blob.id
    assert_in_delta 4.75, clip_length(@entry.media.blob), 0.2
    candidate = candidate_for
    assert candidate.accepted?
    assert_equal [@admin, old_clip, @entry.media.blob], [candidate.resolved_by, candidate.previous_media_blob, candidate.media_blob]
    assert ActiveStorage::Blob.exists?(old_clip.id), "the old clip is kept"
  end

  test "accepting keeps the text, speaker, credits, notes and confirmation as they were" do
    propose
    before = snapshot(@entry)

    Transcription::AcceptRetime.call(candidate_for, by: @admin)

    assert_equal before.values_at(3..), snapshot(@entry).values_at(3..)
  end

  test "the change is versioned with who made it, and the old times are in the version" do
    propose

    assert_difference -> { @entry.versions.count }, 1 do
      Transcription::AcceptRetime.call(candidate_for, by: @admin)
    end

    version = @entry.versions.reorder(:id).last
    assert_equal [@admin.id.to_s, "retime"], [version.whodunnit, version.via]
    assert_equal [9.1, 13.8], [version.reify.region_start.to_f, version.reify.region_end.to_f]
  end

  test "a failed cut leaves the old times and the old clip together" do
    propose
    before = snapshot(@entry)
    AudioSnippetService.any_instance.stubs(:cut).raises(RuntimeError, "Failed to process audio segment: boom")
    service = Transcription::AcceptRetime.new(candidate_for, by: @admin)

    assert_no_difference -> { ActiveStorage::Blob.count } do
      assert_not service.call
    end

    assert_match(/couldn't be cut, so nothing was changed/, service.error)
    assert_equal before, snapshot(@entry)
    assert candidate_for.pending?
  end

  test "a clip of the wrong length is not used" do
    propose
    before = snapshot(@entry)
    short = File.join(Dir.tmpdir, "short-#{SecureRandom.hex(4)}.mp3")
    FileUtils.cp(file_fixture("sample.mp3"), short)
    AudioSnippetService.any_instance.stubs(:cut).returns(short)
    service = Transcription::AcceptRetime.new(candidate_for, by: @admin)

    assert_not service.call
    assert_match(/came out 1.22s long instead of 4.75s/, service.error)
    assert_equal before, snapshot(@entry)
  end

  test "using it twice changes nothing the second time" do
    propose
    candidate = candidate_for
    assert Transcription::AcceptRetime.call(candidate, by: @admin)
    after = snapshot(@entry)

    service = Transcription::AcceptRetime.new(TranscriptionCandidate.find(candidate.id), by: @admin)
    assert_not service.call
    assert_match(/already been accepted/, service.error)
    # A stale copy of the candidate, still saying pending, is refused too.
    stale = Transcription::AcceptRetime.new(candidate.tap { it.status = :pending }, by: @admin)
    assert_not stale.call
    assert_equal after, snapshot(@entry)
  end

  test "a line whose times changed after the proposal is left alone" do
    propose
    @entry.update!(region_start: 10.0)
    service = Transcription::AcceptRetime.new(candidate_for, by: @admin)

    assert_not service.call
    assert_match(/times have changed since/, service.error)
    assert_equal 10.0, @entry.reload.region_start.to_f
    assert candidate_for.pending?
  end

  test "a line confirmed after the proposal is left alone" do
    propose
    @entry.update!(accuracy_status: :confirmed)
    service = Transcription::AcceptRetime.new(candidate_for, by: @admin)

    assert_not service.call
    assert_match(/Deconfirm it first/, service.error)
    assert_equal 9.1, @entry.reload.region_start.to_f
  end

  test "a clip attached while the new one was being cut is not replaced unseen" do
    propose
    real = AudioSnippetService.new(@entry, region: 12.5..17.25)
    entry_id = @entry.id
    late_file = file_fixture("deasaigh.mp3")
    cutter = Object.new
    cutter.define_singleton_method(:cut) do
      real.cut.tap { DictionaryEntry.find(entry_id).media.attach(io: late_file.open, filename: "late.mp3") }
    end
    AudioSnippetService.stubs(:new).returns(cutter)
    service = Transcription::AcceptRetime.new(candidate_for, by: @admin)

    # Only the late clip is new: the one cut for the retime was deleted again.
    assert_difference -> { ActiveStorage::Blob.count }, 1 do
      assert_not service.call
    end
    assert_match(/clip has changed since/, service.error)
    assert_equal ["late.mp3", 9.1], [@entry.reload.media.blob.filename.to_s, @entry.region_start.to_f]
  end

  test "a late job cutting the clip for the old times doesn't attach it" do
    propose
    late_job = AudioSnippetService.new(@entry, region: 9.1..13.8)
    Transcription::AcceptRetime.call(candidate_for, by: @admin)
    new_clip = @entry.reload.media.blob

    path = late_job.process
    assert_nil path
    assert_equal new_clip, @entry.reload.media.blob
  end

  test "a mixture of displaced and aligned lines only moves the displaced ones" do
    # Recording 86's pattern: the opening lines are late by a varying amount,
    # the middle lines are right, and one later line is early.
    displaced = {timed_entry("first", 2.0, 4.0) => [5.5, 8.0], timed_entry("second", 4.0, 6.5) => [8.0, 11.2], timed_entry("late", 40.0, 43.0) => [37.4, 40.1]}
    aligned = [timed_entry("aligned one", 20.0, 23.0), timed_entry("aligned two", 23.0, 26.5), timed_entry("aligned three", 30.0, 33.0)]
    aligned_before = aligned.map { snapshot(it) }

    displaced.each { |entry, (from, to)| assert propose(entry, from:, to:).first }
    displaced.each_key { |entry| assert Transcription::AcceptRetime.call(candidate_for(entry), by: @admin) }

    displaced.each { |entry, times| assert_equal times, [entry.reload.region_start.to_f, entry.region_end.to_f] }
    assert_equal aligned_before, aligned.map { snapshot(it) }
    assert aligned.all? { it.transcription_candidates.none? }
  end

  # Undoing

  test "undoing puts back the old times and the old clip together" do
    propose
    old_clip = @entry.media.blob
    Transcription::AcceptRetime.call(candidate_for, by: @admin)
    retimed_clip = @entry.reload.media.blob

    assert Transcription::RevertRetime.call(candidate_for, by: @admin)

    @entry.reload
    assert_equal [9.1, 13.8, old_clip], [@entry.region_start.to_f, @entry.region_end.to_f, @entry.media.blob]
    assert ActiveStorage::Blob.exists?(retimed_clip.id), "the retimed clip is kept with the candidate"
    candidate = candidate_for
    assert candidate.reverted?
    assert_equal @admin, candidate.reverted_by
    assert_equal "retime_undo", @entry.versions.reorder(:id).last.via
    assert_equal ["a displaced line", 1], [@entry.word_or_phrase, @entry.entry_notes.count]
  end

  test "undoing twice changes nothing the second time" do
    propose
    Transcription::AcceptRetime.call(candidate_for, by: @admin)
    assert Transcription::RevertRetime.call(candidate_for, by: @admin)
    after = snapshot(@entry)

    service = Transcription::RevertRetime.new(candidate_for, by: @admin)
    assert_not service.call
    assert_equal after, snapshot(@entry)
  end

  test "undo is refused once the line has changed again" do
    propose
    Transcription::AcceptRetime.call(candidate_for, by: @admin)
    @entry.reload.update!(region_end: 18.0)
    service = Transcription::RevertRetime.new(candidate_for, by: @admin)

    assert_not service.call
    assert_match(/times have changed since/, service.error)
    assert_equal 18.0, @entry.reload.region_end.to_f
  end

  test "undoing a retime of a line that had no clip cuts one for the old times" do
    @entry.media.purge
    propose
    Transcription::AcceptRetime.call(candidate_for, by: @admin)

    assert Transcription::RevertRetime.call(candidate_for, by: @admin)
    assert_in_delta 4.7, clip_length(@entry.reload.media.blob), 0.2
  end

  private

  def clip_length(blob)
    blob.open { |file| `ffprobe -v error -show_entries format=duration -of csv=p=0 #{file.path}`.to_f }
  end
end
