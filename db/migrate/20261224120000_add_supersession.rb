# A line that repeats another line of the same recording can be superseded
# by it, on a reviewer's say-so: it is kept whole (text, clip, notes, credit,
# history) but left out of the read-along, captions, search, training data
# and counts, until the supersession is undone.
#
# dictionary_entries
# - superseded_by_id: the line kept in its place (same recording). Null for
#   an active line. superseded_at: when.
#
# transcription_candidates, for a `supersede` candidate
# - retained_entry_id: the line that would be kept.
# - entry_snapshot / retained_entry_snapshot: both lines as the proposer read
#   them (Transcription::LineSnapshot). Accepting needs both to still be so.
class AddSupersession < ActiveRecord::Migration[8.1]
  # dictionary_entries has full-text search triggers. Rails adds or drops a
  # foreign key on SQLite by rebuilding the table, which loses them, so the
  # columns are added and removed in place with plain SQL: SQLite allows a
  # nullable column with a REFERENCES clause to be added without a rebuild.
  def up
    execute "ALTER TABLE dictionary_entries ADD COLUMN superseded_by_id integer DEFAULT NULL REFERENCES dictionary_entries(id)"
    execute "ALTER TABLE dictionary_entries ADD COLUMN superseded_at datetime(6) DEFAULT NULL"
    add_index :dictionary_entries, :superseded_by_id

    change_table :transcription_candidates, bulk: true do |t|
      t.references :retained_entry, foreign_key: {to_table: :dictionary_entries}
      t.json :entry_snapshot
      t.json :retained_entry_snapshot
    end
  end

  def down
    change_table :transcription_candidates, bulk: true do |t|
      t.remove_references :retained_entry, foreign_key: {to_table: :dictionary_entries}
      t.remove :entry_snapshot, :retained_entry_snapshot
    end

    remove_index :dictionary_entries, :superseded_by_id
    execute "ALTER TABLE dictionary_entries DROP COLUMN superseded_at"
    execute "ALTER TABLE dictionary_entries DROP COLUMN superseded_by_id"
  end
end
