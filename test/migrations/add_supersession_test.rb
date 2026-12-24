require "test_helper"
require Rails.root.join("db/migrate/20261224120000_add_supersession")

# dictionary_entries has full-text search triggers, which a table rebuild
# (how Rails adds a foreign key on SQLite) would silently drop.
class AddSupersessionTest < ActiveSupport::TestCase
  TRIGGERS = %w[delete_search insert_search update_search].freeze

  setup do
    @migration = AddSupersession.new
    @migration.verbose = false
    @migration.migrate(:down)
  end

  teardown do
    DictionaryEntry.reset_column_information
    TranscriptionCandidate.reset_column_information
  end

  def triggers
    ActiveRecord::Base.connection.select_values("SELECT name FROM sqlite_master WHERE type = 'trigger' AND tbl_name = 'dictionary_entries' ORDER BY name")
  end

  test "both ways keep the search triggers, and search still finds a new line" do
    assert_equal TRIGGERS, triggers

    @migration.migrate(:up)
    DictionaryEntry.reset_column_information

    assert_equal TRIGGERS, triggers
    assert_includes DictionaryEntry.column_names, "superseded_by_id"
    assert_includes ActiveRecord::Base.connection.foreign_keys(:dictionary_entries).map(&:column), "superseded_by_id"
    entry = DictionaryEntry.create!(owner: users(:two), word_or_phrase: "zyxwvut", translation: "a word nobody else has")
    assert_equal [entry.id], DictionaryEntry.search("zyxwvut").ids
  end
end
