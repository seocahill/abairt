# Additive only. Lets the admin MCP assistant suggest Irish corrections:
# - transcription_runs.source: a run is a Fotheidil re-transcription (0, every
#   existing run) or a batch of the assistant's suggestions (1), reviewed the
#   same way.
# - versions.via: how a change was made ("mcp" for the assistant), since the
#   assistant acts as the admin who signed it in. Null for every existing row.
class AddAssistantSuggestions < ActiveRecord::Migration[8.1]
  def change
    add_column :transcription_runs, :source, :integer, default: 0, null: false
    add_column :versions, :via, :string
  end
end
