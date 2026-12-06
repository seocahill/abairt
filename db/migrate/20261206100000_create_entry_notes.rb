# Notes added to an entry one at a time: each is its own row with who
# wrote it and when, so adding one never replaces anyone else's. The older
# free-text dictionary_entries.notes column is left as it is.
class CreateEntryNotes < ActiveRecord::Migration[8.1]
  def change
    create_table :entry_notes do |t|
      t.references :dictionary_entry, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.text :body, null: false
      t.string :via
      t.timestamps
    end
  end
end
