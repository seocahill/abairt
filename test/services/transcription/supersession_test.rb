require "test_helper"

# Proposing, accepting and undoing the superseding of a line that repeats
# another line of its recording (ProposeSupersession, AcceptSupersession,
# RevertSupersession), on the shape of recording 120 around 146s.
class Transcription::SupersessionTest < ActiveSupport::TestCase
  include RepeatedLines

  setup do
    @admin = users(:admin)
    build_repeated_lines
  end

  # Everything about a line that superseding must leave alone.
  def everything(entry)
    entry.reload
    [entry.word_or_phrase, entry.translation, entry.region_start, entry.region_end, entry.speaker_id, entry.translator_id,
      entry.accuracy_status, entry.media.blob&.id, entry.entry_notes.pluck(:id), entry.versions.pluck(:id), entry.tag_list.sort]
  end

  # Proposing

  test "proposing changes nothing on either line" do
    before = [everything(@repeat), everything(@kept), @repeat.updated_at, @kept.updated_at]
    candidate = nil

    assert_no_difference -> { PaperTrail::Version.count } do
      candidate = proposed_supersession
    end

    assert_equal before, [everything(@repeat), everything(@kept), @repeat.reload.updated_at, @kept.reload.updated_at]
    assert candidate.pending?
    assert candidate.supersede?
    assert candidate.transcription_run.assistant?
    assert_equal @kept, candidate.retained_entry
    assert_equal Transcription::LineSnapshot.of(@repeat), candidate.entry_snapshot
    assert_equal Transcription::LineSnapshot.of(@kept), candidate.retained_entry_snapshot
    assert_includes DictionaryEntry.active, @repeat
  end

  test "a credited line can be proposed" do
    @repeat.update!(translator: users(:two))

    ok, service = propose_supersession
    assert ok, service.error
  end

  test "a second proposal for a line still waiting replaces the first; a decided one is refused while the review is open" do
    proposed_supersession(@second_voice, retained: @first_voice) # keeps the review open
    first = proposed_supersession(evidence: "first")
    second = proposed_supersession(evidence: "second")
    assert_equal first, second
    assert_equal "second", second.reload.evidence

    second.dismiss(by: @admin)
    ok, service = propose_supersession
    refute ok
    assert_match(/already dismissed/, service.error)
  end

  test "refusals leave both lines alone and propose nothing" do
    other_recording = voice_recordings(:one)
    elsewhere = DictionaryEntry.create!(voice_recording: other_recording, owner: users(:two), word_or_phrase: "elsewhere", region_start: 1, region_end: 2)
    cases = {
      "no evidence" => [{evidence: " "}, /evidence/],
      "itself" => [{retained: @repeat}, /itself/],
      "another recording" => [{retained: elsewhere}, /different recording/],
      "stale text" => [{expected: as_read(@repeat).merge("word_or_phrase" => "something else")}, /word_or_phrase of this line changed/],
      "stale times of the kept line" => [{expected_retained: as_read(@kept).merge("region_start" => "12.4")}, /region_start of line #{@kept.id} changed/],
      "stale update" => [{expected: as_read(@repeat).merge("updated_at" => 1.day.ago.iso8601(3))}, /updated_at of this line changed/],
      "fields left out" => [{expected: as_read(@repeat).except("translation", "updated_at")}, /Give translation and updated_at for this line/]
    }

    cases.each do |name, (args, message)|
      assert_no_difference -> { TranscriptionCandidate.count }, name do
        ok, service = propose_supersession(**args)
        refute ok, name
        assert_match message, service.error, name
      end
    end
  end

  test "a confirmed line is refused until it is deconfirmed, and nothing is deconfirmed for it" do
    @repeat.update!(accuracy_status: :confirmed)

    ok, service = propose_supersession
    refute ok
    assert_match(/confirmed. Deconfirm it first/, service.error)
    assert @repeat.reload.confirmed?
  end

  test "a line without times is refused" do
    @repeat.update_columns(region_start: nil, region_end: nil)

    ok, service = propose_supersession
    refute ok
    assert_match(/no times/, service.error)
  end

  test "overlapping times are not a reason the service reads: the evidence is the proposer's, shown to the reviewer" do
    candidate = proposed_supersession(@second_voice, retained: @first_voice, evidence: "They overlap")

    assert_equal "They overlap", candidate.evidence
    assert candidate.pending?, "a proposal is only ever a proposal"
    assert_includes DictionaryEntry.active, @second_voice
  end

  # Accepting

  test "accepting supersedes the line and changes nothing else on either line" do
    candidate = proposed_supersession
    repeat_before = everything(@repeat)
    kept_before = everything(@kept)
    kept_updated_at = @kept.reload.updated_at

    assert Transcription::AcceptSupersession.call(candidate, by: @admin)

    @repeat.reload
    assert_equal @kept, @repeat.superseded_by
    assert_in_delta Time.current, @repeat.superseded_at, 5
    assert_equal repeat_before[0..8], everything(@repeat)[0..8], "text, times, credit, clip and notes are kept"
    assert_equal kept_before, everything(@kept)
    assert_equal kept_updated_at, @kept.reload.updated_at
    assert candidate.reload.accepted?
    assert_equal @admin, candidate.resolved_by
    assert_not_includes DictionaryEntry.active, @repeat
    assert_includes DictionaryEntry.superseded, @repeat
    assert DictionaryEntry.exists?(@repeat.id), "the row is kept"
  end

  test "accepting is recorded in the line's history, with who and how" do
    candidate = proposed_supersession

    assert_difference -> { @repeat.versions.count }, 1 do
      Transcription::AcceptSupersession.call(candidate, by: @admin)
    end

    version = @repeat.versions.last
    assert_equal @admin.id.to_s, version.whodunnit
    assert_equal "supersede", version.via
    assert_nil version.reify.superseded_by_id, "the version keeps the line as it was before"
  end

  test "accepting goes through the review's accept, one at a time" do
    candidate = proposed_supersession

    assert_nil Transcription::ResolveCandidate.call(candidate, by: @admin, status: "accepted")
    assert @repeat.reload.superseded?
  end

  test "accept all and use selected never supersede" do
    candidate = proposed_supersession
    run = candidate.transcription_run

    Transcription::AcceptAll.call(run, by: @admin, seen_at: Time.current, ids: [candidate.id])
    Transcription::AcceptAll.call(run, by: @admin, seen_at: Time.current)

    assert candidate.reload.pending?
    assert_not @repeat.reload.superseded?
  end

  test "accepting is refused when either line changed after it was proposed" do
    changes = {
      "the line's text" => -> { @repeat.update!(word_or_phrase: "changed") },
      "the line's credit" => -> { @repeat.update!(translator: users(:two)) },
      "the line's clip" => -> { @repeat.media.attach(io: StringIO.new("new"), filename: "new.mp3", content_type: "audio/mpeg") },
      "the kept line's times" => -> { @kept.update!(region_start: 12.5) },
      "the line was confirmed" => -> { @repeat.update!(accuracy_status: :confirmed) }
    }

    changes.each do |name, change|
      build_repeated_lines
      candidate = proposed_supersession
      change.call

      refute Transcription::AcceptSupersession.call(candidate, by: @admin), name
      assert candidate.reload.pending?, name
      assert_not @repeat.reload.superseded?, name
    end
  end

  test "the refusal says what changed" do
    candidate = proposed_supersession
    @repeat.update!(word_or_phrase: "changed")

    service = Transcription::AcceptSupersession.new(candidate, by: @admin)
    refute service.call
    assert_match(/This line has changed since this was proposed \(word or phrase\)/, service.error)
  end

  test "accepting twice changes nothing the second time" do
    candidate = proposed_supersession
    assert Transcription::AcceptSupersession.call(candidate, by: @admin)

    service = Transcription::AcceptSupersession.new(candidate, by: @admin)
    assert_no_difference -> { PaperTrail::Version.count } do
      refute service.call
    end
    assert_match(/already been accepted/, service.error)
  end

  test "if the decision can't be recorded, the line isn't superseded either" do
    candidate = proposed_supersession
    candidate.define_singleton_method(:update!) { |*| raise ActiveRecord::RecordInvalid, self }

    refute Transcription::AcceptSupersession.call(candidate, by: @admin)

    assert_not @repeat.reload.superseded?
    assert TranscriptionCandidate.find(candidate.id).pending?
  end

  test "no chains: a superseded line can't be kept in another's place, nor a kept line superseded" do
    third = repeated_line("the repeated words", 400.0, 402.0)
    first = proposed_supersession
    later_by_repeat = proposed_supersession(third, retained: @repeat)
    kept_by_third = proposed_supersession(@kept, retained: third)
    assert Transcription::AcceptSupersession.call(first, by: @admin)

    service = Transcription::AcceptSupersession.new(later_by_repeat, by: @admin)
    refute service.call
    assert_match(/changed since this was proposed|is itself superseded/, service.error)

    ok, service = propose_supersession(third, retained: @repeat)
    refute ok
    assert_match(/itself superseded/, service.error)

    refute Transcription::AcceptSupersession.call(kept_by_third, by: @admin)
    ok, service = propose_supersession(@kept, retained: third)
    refute ok
    assert_match(/Other lines are superseded by this one/, service.error)
    assert_not @kept.reload.superseded?
  end

  test "two lines can't supersede each other" do
    one_way = proposed_supersession
    other_way = proposed_supersession(@kept, retained: @repeat)

    assert Transcription::AcceptSupersession.call(one_way, by: @admin)
    refute Transcription::AcceptSupersession.call(other_way, by: @admin)
    assert_not @kept.reload.superseded?
  end

  test "the model refuses a line of another recording, and itself" do
    elsewhere = DictionaryEntry.create!(voice_recording: voice_recordings(:one), owner: users(:two), word_or_phrase: "elsewhere", region_start: 1, region_end: 2)

    refute @repeat.update(superseded_by: elsewhere)
    assert_match(/different recording/, @repeat.errors.full_messages.to_sentence)
    refute @repeat.reload.update(superseded_by: @repeat)
    assert_match(/itself/, @repeat.errors.full_messages.to_sentence)
  end

  test "a line others are superseded by can't be deleted" do
    Transcription::AcceptSupersession.call(proposed_supersession, by: @admin)

    refute @kept.destroy
    assert DictionaryEntry.exists?(@kept.id)
  end

  test "a superseded line isn't retimed" do
    Transcription::AcceptSupersession.call(proposed_supersession, by: @admin)

    service = Transcription::ProposeRetime.new(@repeat.reload, by: @admin, expected_start: 146.73, expected_end: 148.78,
      region_start: 150.0, region_end: 152.0, evidence: "x")
    refute service.call
    assert_match(/superseded/, service.error)
  end

  # Undoing

  test "undoing makes the line active again, exactly as it was, and is recorded" do
    candidate = proposed_supersession
    before = everything(@repeat)
    Transcription::AcceptSupersession.call(candidate, by: @admin)

    assert Transcription::RevertSupersession.call(candidate.reload, by: @admin)

    @repeat.reload
    assert_nil @repeat.superseded_by_id
    assert_nil @repeat.superseded_at
    assert_equal before[0..8], everything(@repeat)[0..8]
    assert_includes DictionaryEntry.active, @repeat
    assert candidate.reload.reverted?
    assert_equal @admin, candidate.reverted_by
    assert_equal %w[supersede supersede_undo], @repeat.versions.last(2).map(&:via)
  end

  test "undoing is refused when the line changed after it was superseded, or isn't superseded by it any more" do
    candidate = proposed_supersession
    Transcription::AcceptSupersession.call(candidate, by: @admin)
    @repeat.reload.update!(translation: "changed meanwhile")

    service = Transcription::RevertSupersession.new(candidate.reload, by: @admin)
    refute service.call
    assert_match(/changed since it was superseded/, service.error)
    assert @repeat.reload.superseded?

    @repeat.update_columns(superseded_by_id: nil)
    service = Transcription::RevertSupersession.new(candidate.reload, by: @admin)
    refute service.call
    assert_match(/isn't superseded by line #{@kept.id} any more/, service.error)
  end

  test "only an accepted supersession can be undone, and only once" do
    candidate = proposed_supersession
    refute Transcription::RevertSupersession.call(candidate, by: @admin)

    Transcription::AcceptSupersession.call(candidate, by: @admin)
    assert Transcription::RevertSupersession.call(candidate.reload, by: @admin)
    refute Transcription::RevertSupersession.call(candidate.reload, by: @admin)
  end
end
