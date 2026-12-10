# Why a person kept the current line instead of a suggestion, so the assistant
# can look up its rejected suggestions and learn from them.
class AddReviewNoteToTranscriptionCandidates < ActiveRecord::Migration[8.1]
  def change
    add_column :transcription_candidates, :review_note, :text
    add_index :transcription_candidates, [:status, :resolved_at]
  end
end
