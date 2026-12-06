# Waveform peaks move off the voice_recordings row (#124), so queries that load
# whole recordings no longer drag a blob of up to ~400 KB along. Additive: the
# new table is filled by copying the peaks already stored, and the old
# voice_recordings.peaks column is left untouched (the app ignores it; dropping
# it is a separate step for the owner).
class CreateWaveforms < ActiveRecord::Migration[8.1]
  def change
    create_table :waveforms do |t|
      t.references :voice_recording, null: false, foreign_key: true, index: {unique: true}
      t.integer :samples_per_second, null: false
      t.json :data, null: false
      t.timestamps
    end

    reversible do |dir|
      dir.up do
        execute <<~SQL
          INSERT INTO waveforms (voice_recording_id, samples_per_second, data, created_at, updated_at)
          SELECT id, json_extract(peaks, '$.samples_per_second'), json_extract(peaks, '$.data'), CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
          FROM voice_recordings
          WHERE json_valid(peaks)
            AND json_type(peaks, '$.samples_per_second') = 'integer'
            AND json_type(peaks, '$.data') = 'array'
            AND json_array_length(peaks, '$.data') > 0
        SQL
      end
    end
  end
end
