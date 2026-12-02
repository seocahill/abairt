# Additive only (#230): one row per database snapshot and per monthly restore
# check, so the admin dashboard can say when backups last worked. No content
# table changes.
class CreateBackupChecks < ActiveRecord::Migration[8.1]
  def change
    create_table :backup_checks do |t|
      t.string :kind, null: false
      t.string :database_name, null: false
      t.boolean :ok, null: false
      t.text :details
      t.timestamps
    end
    add_index :backup_checks, [:kind, :created_at]
  end
end
