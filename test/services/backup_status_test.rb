require "test_helper"

class BackupStatusTest < ActiveSupport::TestCase
  test "before any snapshot or restore check there is nothing to report and nothing wrong" do
    status = BackupStatus.new

    assert_nil status.last_snapshot
    assert_nil status.last_restore
    assert status.ok?
  end

  test "fresh snapshots of both databases and a passed restore check are ok" do
    oldest = snapshot("primary", ago: 2.hours)
    snapshot("vectors", ago: 1.hour)
    restore(ok: true)

    status = BackupStatus.new

    assert status.ok?
    assert_equal oldest, status.last_snapshot, "the line should not claim a database is fresher than it is"
    assert_equal %w[primary vectors], status.snapshotted_databases
  end

  test "a snapshot older than 12 hours needs attention" do
    snapshot("primary", ago: 13.hours)
    snapshot("vectors", ago: 1.hour)

    status = BackupStatus.new
    assert_equal "Primary snapshot is older than 12 hours", status.problem
    assert_operator status.last_snapshot.created_at, :<, 12.hours.ago
  end

  test "a database that has never been snapshotted needs attention once backups have run for 12 hours" do
    snapshot("primary", ago: 1.hour)
    assert BackupStatus.new.ok?, "both jobs start together, so a fresh start isn't a problem"

    snapshot("primary", ago: 13.hours)
    assert_equal "No vectors snapshot yet", BackupStatus.new.problem
  end

  test "a failed restore check needs attention, with its reason" do
    snapshot("primary", ago: 1.hour)
    restore(ok: false, details: "users: snapshot has 5 rows, live has 9")

    assert_equal "Last restore check failed: users: snapshot has 5 rows, live has 9", BackupStatus.new.problem
  end

  test "the newest snapshot attempt failing needs attention, even after an earlier success" do
    snapshot("vectors", ago: 3.hours)
    snapshot("vectors", ago: 1.hour, ok: false, details: "not enough space")

    status = BackupStatus.new
    assert_equal "Vectors snapshot failed: not enough space", status.problem
    assert_equal %w[vectors], status.snapshotted_databases
  end

  private

  def snapshot(database, ago:, ok: true, details: "fine")
    BackupCheck.create!(kind: "snapshot", database_name: database, ok: ok, details: details, created_at: ago.ago)
  end

  def restore(ok:, details: "fine")
    BackupCheck.create!(kind: "restore", database_name: "primary", ok: ok, details: details)
  end
end
