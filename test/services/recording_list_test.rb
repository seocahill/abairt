require "test_helper"

class RecordingListTest < ActiveSupport::TestCase
  setup do
    @ana = User.create!(name: "Ana", email: "ana@example.test", role: :speaker, dialect: :acaill, voice: :female)
    @bea = User.create!(name: "Bea", email: "bea@example.test", role: :speaker, dialect: :tuaisceart_mhaigh_eo, voice: :male)
    @mixed = recording("Mixed", [@bea, @ana])
    @plain = recording("Plain", [@bea])
  end

  test "a dialect lists recordings with a speaker in it, and the cards name only those speakers" do
    list = RecordingList.new(dialect: "acaill")
    page = list.recordings.to_a
    list.preload_speakers(page)

    assert_equal [@mixed], page
    assert_equal [@ana], page.first.speakers.to_a
  end

  test "without a filter every recording is listed and the cards name all their speakers" do
    list = RecordingList.new(order: "oldest")
    page = list.recordings.where(id: [@mixed.id, @plain.id]).to_a
    list.preload_speakers(page)

    assert_equal [@mixed, @plain], page
    assert_equal [@bea, @ana], page.first.speakers.to_a
  end

  test "a recording found only by a speaker's name names that speaker; one found by title names all" do
    list = RecordingList.new(search: "ana")
    page = list.recordings.to_a
    list.preload_speakers(page)
    assert_equal [@ana], page.find { it == @mixed }.speakers.to_a

    list = RecordingList.new(search: "mixed")
    page = list.recordings.to_a
    list.preload_speakers(page)
    assert_equal [@ana, @bea].sort_by(&:id), page.first.speakers.to_a
  end

  test "an unknown order falls back to newest" do
    assert_equal RecordingList.new.recordings.to_sql, RecordingList.new(order: "sideways").recordings.to_sql
  end

  private

  def recording(title, speakers)
    VoiceRecording.create!(title: title, owner: users(:one)).tap do |rec|
      speakers.each_with_index { |who, i| rec.dictionary_entries.create!(speaker: who, owner: users(:one), region_start: i, region_end: i + 1) }
    end
  end
end
