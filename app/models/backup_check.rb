# frozen_string_literal: true

# The outcome of one database snapshot or one restore check (#230). Written by
# DatabaseSnapshot and DatabaseRestoreCheck, read by BackupStatus for the admin
# dashboard.
class BackupCheck < ApplicationRecord
  KINDS = %w[snapshot restore].freeze

  validates :kind, inclusion: {in: KINDS}
  validates :database_name, presence: true
  validates :ok, inclusion: {in: [true, false]}

  scope :snapshots, -> { where(kind: "snapshot") }
  scope :restores, -> { where(kind: "restore") }
  scope :passed, -> { where(ok: true) }
  scope :newest_first, -> { order(created_at: :desc, id: :desc) }
end
