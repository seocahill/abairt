require "test_helper"

class Transcription::AsrProvenanceTest < ActiveSupport::TestCase
  TEXT = "Bhí sé ag cur báistí"

  setup do
    @recording = voice_recordings(:one)
  end

  def entry(word_or_phrase: TEXT, **attrs)
    DictionaryEntry.create!({voice_recording: @recording, owner: users(:one), speaker: users(:temporary),
                             word_or_phrase: word_or_phrase, region_start: 1, region_end: 2}.merge(attrs))
  end

  def hypothesis(entry, text = TEXT)
    AsrHypothesis.create!(dictionary_entry: entry, provider: "abair", text: text)
  end

  def provenance(entry)
    Transcription::AsrProvenance.new(entry.reload)
  end

  test "untouched ASR with its raw output kept is untouched" do
    line = entry
    hypothesis(line)

    assert provenance(line).untouched?
    assert_equal :asr_hypothesis, provenance(line).evidence
  end

  test "the machine filling in a blank line is not an edit" do
    line = entry(word_or_phrase: nil)
    hypothesis(line)
    line.update!(word_or_phrase: TEXT, translation: "It was raining")

    assert provenance(line).untouched?, provenance(line).refusal
  end

  test "a person filling in a blank line is an edit" do
    line = entry(word_or_phrase: nil)
    hypothesis(line)
    PaperTrail.request(whodunnit: users(:one).id.to_s) { line.update!(word_or_phrase: TEXT) }

    assert_match(/edited before/, provenance(line).refusal)
  end

  test "a version that changes nothing reveals a gap in the history" do
    line = entry
    hypothesis(line)
    line.versions.create!(event: "update", whodunnit: users(:one).id.to_s,
      object: line.attributes.slice("word_or_phrase", "translation", "accuracy_status").merge("accuracy_status" => 0))

    assert_match(/gaps/, provenance(line).refusal)
  end

  test "an unreadable snapshot makes provenance unknown" do
    line = entry
    hypothesis(line)
    line.versions.create!(event: "update", object: {"translation" => "x"})

    assert_match(/cannot be read/, provenance(line).refusal)
  end

  test "kept raw output that differs from the Irish rules out the segment fallback" do
    @recording.update!(diarization_data: {"segments" => [{"id" => "0001", "text" => TEXT, "checked" => false}]})
    line = entry(region_id: "0001")
    hypothesis(line, "something else")

    assert_nil provenance(line).evidence
    refute provenance(line).untouched?
  end

  test "a segment id matched more than once is ambiguous" do
    segment = {"id" => "0001", "text" => TEXT, "checked" => false}
    @recording.update!(diarization_data: {"segments" => [segment, segment]})
    line = PaperTrail.request(enabled: false) { entry(region_id: "0001") }

    assert_nil provenance(line).evidence
  end

  test "a legacy segment with no checked flag is not proof" do
    @recording.update!(diarization_data: {"segments" => [{"id" => "0001", "text" => TEXT}]})
    line = PaperTrail.request(enabled: false) { entry(region_id: "0001") }

    refute provenance(line).untouched?
  end
end
