# A `retime` candidate: new times for an entry that has times already,
# proposed by the admin MCP assistant and published by a reviewer.
#
# - previous_region_start/end: the times the proposer saw, and so the ones the
#   entry must still have when it is accepted. Once accepted, the times it had.
# - previous_media_blob_id: the clip the entry had before, kept (not purged)
#   so undoing puts it back. media_blob_id: the clip cut for the new times.
# - evidence: why the proposer thinks the times are wrong.
# - reverted_by/at: who undid an accepted retime, and when.
class AddRetimingToTranscriptionCandidates < ActiveRecord::Migration[8.1]
  def change
    change_table :transcription_candidates, bulk: true do |t|
      t.decimal :previous_region_start
      t.decimal :previous_region_end
      t.text :evidence
      t.references :previous_media_blob, foreign_key: {to_table: :active_storage_blobs, on_delete: :nullify}
      t.references :media_blob, foreign_key: {to_table: :active_storage_blobs, on_delete: :nullify}
      t.references :reverted_by, foreign_key: {to_table: :users}
      t.datetime :reverted_at
    end
  end
end
