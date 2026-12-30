# How a candidate was decided: null on the review page, "mcp" when the admin
# told their assistant to accept it (accept_suggestion). Versions keep the
# service's own `via` ("retime", "supersede", "mcp_suggestion"), so this is
# where an acceptance through the assistant is recorded.
class AddResolvedViaToTranscriptionCandidates < ActiveRecord::Migration[8.1]
  def change
    add_column :transcription_candidates, :resolved_via, :string
  end
end
