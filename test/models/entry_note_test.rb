# frozen_string_literal: true

require "test_helper"

class EntryNoteTest < ActiveSupport::TestCase
  setup do
    @entry = dictionary_entries(:two) # confirmed
  end

  test "a note goes on a confirmed entry and leaves its text, English and confirmation alone" do
    assert_no_difference -> { @entry.versions.count } do
      @entry.entry_notes.create!(user: users(:admin), body: "Heard as 'éirí' in Acaill too")
    end

    @entry.reload
    assert @entry.confirmed?
    assert_equal ["Cén chaoi gur éirigh leat", "How did you get on"], [@entry.word_or_phrase, @entry.translation]
  end

  test "notes are added alongside earlier ones, oldest first" do
    first = @entry.entry_notes.create!(user: users(:one), body: "First")
    second = @entry.entry_notes.create!(user: users(:admin), body: "Second")

    assert_equal [first, second], @entry.reload.entry_notes.to_a
  end

  test "a saved note can't be changed" do
    note = @entry.entry_notes.create!(user: users(:admin), body: "Original")

    assert_raises(ActiveRecord::ReadOnlyRecord) { note.update!(body: "Replaced") }
    assert_equal "Original", note.reload.body
  end

  test "a note needs a body that isn't too long" do
    assert_not EntryNote.new(dictionary_entry: @entry, user: users(:admin), body: " ").valid?
    assert_not EntryNote.new(dictionary_entry: @entry, user: users(:admin), body: "a" * (EntryNote::MAX_LENGTH + 1)).valid?
  end

  test "deleting the entry deletes its notes" do
    entry = dictionary_entries(:one)
    entry.entry_notes.create!(user: users(:admin), body: "Note")

    assert_difference -> { EntryNote.count }, -1 do
      entry.destroy!
    end
  end
end
