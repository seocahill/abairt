# frozen_string_literal: true

# A note on a dictionary entry: research, a doubt about a form, where else a
# phrase turns up. Notes are only ever added, never edited, so one person's
# note can't overwrite another's, and adding one leaves the entry's Irish,
# English and confirmation exactly as they were.
#
#   EntryNote.create!(dictionary_entry: entry, user: admin, body: "...", via: "mcp")
class EntryNote < ApplicationRecord
  MAX_LENGTH = 5_000

  belongs_to :dictionary_entry
  belongs_to :user

  validates :body, presence: true, length: {maximum: MAX_LENGTH}

  scope :in_order, -> { order(:created_at, :id) }

  def readonly?
    persisted?
  end
end
