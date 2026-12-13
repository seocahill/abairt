require "test_helper"

class CheckQueueTest < ActiveSupport::TestCase
  setup do
    @recording = voice_recordings(:one)
    @recording.dictionary_entries.destroy_all
    @first, @second, @third = [1, 2, 3].map do |n|
      DictionaryEntry.create!(voice_recording: @recording, speaker: users(:one), owner: users(:one),
        word_or_phrase: "line #{n}", region_start: n, region_end: n + 1)
    end
    @queue = CheckQueue.new(@recording)
  end

  test "starts at the first unchecked line" do
    assert_equal @first, @queue.current
    @first.update!(accuracy_status: :confirmed)
    assert_equal @second, CheckQueue.new(@recording).current
  end

  test "asks for a given line, unless it is already checked" do
    assert_equal @third, @queue.current(@third.id)
    @third.update!(accuracy_status: :confirmed)
    assert_equal @first, @queue.current(@third.id)
  end

  test "moves forward and back, wrapping round" do
    assert_equal @second, @queue.following(@first)
    assert_equal @first, @queue.following(@third)
    assert_equal @first, @queue.preceding(@second)
    assert_equal @third, @queue.preceding(@first)
  end

  test "has nowhere to go when it is the only line left" do
    @second.update!(accuracy_status: :confirmed)
    @third.update!(accuracy_status: :confirmed)
    assert_nil CheckQueue.new(@recording).following(@first)
  end

  test "counts what is left and the whole" do
    @first.update!(accuracy_status: :confirmed)
    queue = CheckQueue.new(@recording)
    assert_equal 2, queue.remaining
    assert_equal 3, queue.total
  end

  test "the context runs from two lines before to two after, checked or not" do
    @fourth, @fifth = [4, 5].map do |n|
      DictionaryEntry.create!(voice_recording: @recording, speaker: users(:one), owner: users(:one),
        word_or_phrase: "line #{n}", region_start: n, region_end: n + 1, accuracy_status: :confirmed)
    end

    assert_equal [1.0, 6.0], @queue.context(@third)
    assert_equal [1.0, 4.0], @queue.context(@first)
    assert_equal [1.0, 3.0], @queue.context(@first, around: 1)
  end

  test "a line with no times has no context" do
    @first.update_columns(region_start: nil, region_end: nil)
    assert_nil @queue.context(@first.reload)
  end

  test "nearby: the lines either side, checked or not, in the order heard" do
    @first.update!(accuracy_status: :confirmed)

    assert_equal [@first, @second, @third], @queue.nearby(@second)
    assert_equal [@second, @third], @queue.nearby(@third, before: 1)
    assert_equal [@first, @second], @queue.nearby(@first, after: 1)
  end
end
