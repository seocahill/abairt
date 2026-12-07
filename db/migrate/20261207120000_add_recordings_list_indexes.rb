# The recordings list filters by speaker with a subquery on dictionary_entries
# (speaker_id -> voice_recording_id), and lists newest first by default (#207).
# Both indexes only add; nothing is rewritten.
class AddRecordingsListIndexes < ActiveRecord::Migration[8.1]
  def change
    add_index :dictionary_entries, [:speaker_id, :voice_recording_id]
    add_index :voice_recordings, :created_at
  end
end
