require "test_helper"

class LineContextTest < ActiveSupport::TestCase
  setup do
    @recording = voice_recordings(:one)
    @recording.dictionary_entries.destroy_all
    @lines = (1..5).map do |n|
      DictionaryEntry.create!(voice_recording: @recording, speaker: users(:one), owner: users(:one),
        word_or_phrase: "line #{n}", region_start: n, region_end: n + 1)
    end
    @context = LineContext.new([@recording.id])
  end

  test "runs from two lines before to two after" do
    assert_equal [1.0, 6.0], @context.around(@lines[2])
    assert_equal [2.0, 5.0], @context.around(@lines[2], lines: 1)
  end

  test "stops at the ends of the recording" do
    assert_equal [1.0, 4.0], @context.around(@lines.first)
    assert_equal [3.0, 6.0], @context.around(@lines.last)
  end

  test "keeps recordings apart and loads them all at once" do
    other = DictionaryEntry.create!(voice_recording: voice_recordings(:two), speaker: users(:one), owner: users(:one),
      word_or_phrase: "elsewhere", region_start: 2.5, region_end: 50, added_in_review: true)

    assert_queries_count(1) { @context = LineContext.new([@recording.id, voice_recordings(:two).id]) }
    assert_equal [1.0, 4.0], @context.around(@lines.first)
    assert_equal [2.5, 50.0], @context.around(other)
  end

  test "is nil for a line with no times" do
    @lines.first.update_columns(region_start: nil, region_end: nil)
    assert_nil LineContext.new([@recording.id]).around(@lines.first.reload)
  end

  test "neighbour_ids are the lines either side, in time order, without the line itself" do
    assert_equal [@lines[0], @lines[1], @lines[3], @lines[4]].map(&:id), @context.neighbour_ids(@lines[2], lines: 3)
    assert_equal [@lines[1], @lines[3]].map(&:id), @context.neighbour_ids(@lines[2], lines: 1)
  end

  test "neighbour_ids stop at the ends without wrapping" do
    assert_equal @lines[1..3].map(&:id), @context.neighbour_ids(@lines.first)
    assert_equal @lines[1..3].map(&:id), @context.neighbour_ids(@lines.last)
  end

  test "neighbour_ids are empty for a line with no times" do
    @lines.first.update_columns(region_start: nil, region_end: nil)
    assert_equal [], LineContext.new([@recording.id]).neighbour_ids(@lines.first.reload)
  end
end
