# frozen_string_literal: true

# One note on an entry, with who added it and when.
class Mcp::EntryNoteSerializer
  include Alba::Resource

  attributes :id, :body, :via

  attribute :by do |note|
    note.user.name
  end

  attribute :added_at do |note|
    note.created_at.iso8601
  end
end
