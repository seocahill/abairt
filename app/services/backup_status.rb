# frozen_string_literal: true

# What the admin dashboard says about backups (#230): when each database was
# last snapshotted, how the last restore check went, and the reason if
# something needs attention.
#
#   BackupStatus.new.problem  # => nil when all is well
class BackupStatus
  DATABASES = %w[primary vectors].freeze
  STALE_AFTER = 12.hours

  def initialize(now: Time.current)
    @now = now
  end

  # The newest snapshot attempt per database, passed or failed.
  def latest_snapshots
    @latest_snapshots ||= newest_per_database(BackupCheck.snapshots)
  end

  # The newest good snapshot per database.
  def passed_snapshots
    @passed_snapshots ||= newest_per_database(BackupCheck.snapshots.passed)
  end

  # Every database has a good snapshot at least this recent.
  def last_snapshot
    passed_snapshots.min_by(&:created_at)
  end

  def snapshotted_databases
    passed_snapshots.map(&:database_name)
  end

  def last_restore
    return @last_restore if defined?(@last_restore)

    @last_restore = BackupCheck.restores.newest_first.first
  end

  def problem
    failed_restore || failed_snapshot || missing_snapshot || stale_snapshot
  end

  def ok?
    problem.nil?
  end

  private

  def newest_per_database(scope)
    DATABASES.filter_map { |name| scope.where(database_name: name).newest_first.first }
  end

  def failed_restore
    "Last restore check failed: #{last_restore.details}" if last_restore && !last_restore.ok?
  end

  def failed_snapshot
    failed = latest_snapshots.find { !it.ok? }
    "#{failed.database_name.capitalize} snapshot failed: #{failed.details}" if failed
  end

  # Snapshots have been running for longer than STALE_AFTER and a database
  # still has none: its job isn't running.
  def missing_snapshot
    missing = DATABASES - snapshotted_databases
    first = BackupCheck.snapshots.minimum(:created_at) if missing.any?
    "No #{missing.first} snapshot yet" if first && first < @now - STALE_AFTER
  end

  def stale_snapshot
    stale = passed_snapshots.find { it.created_at < @now - STALE_AFTER }
    "#{stale.database_name.capitalize} snapshot is older than #{STALE_AFTER.inspect}" if stale
  end
end
