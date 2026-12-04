# frozen_string_literal: true

# The outcome of one monthly restore check (#230, #243). Written by
# DatabaseRestoreCheck, read by BackupStatus for the admin backup card. Rows
# of kind "snapshot" are history from the snapshot backups that Litestream
# replaced; nothing writes them now.
class BackupCheck < ApplicationRecord
  KINDS = %w[restore].freeze

  validates :kind, inclusion: {in: KINDS}
  validates :database_name, presence: true
  validates :ok, inclusion: {in: [true, false]}

  scope :restores, -> { where(kind: "restore") }
  scope :newest_first, -> { order(created_at: :desc, id: :desc) }
end
