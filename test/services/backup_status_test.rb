require "test_helper"

class BackupStatusTest < ActiveSupport::TestCase
  RUNNING = {pid: "42", status: "sleeping", started: DateTime.new(2026, 12, 4, 9)}.freeze

  test "Litestream set up, running and up to date, with no restore check yet, is ok" do
    status = backup_status(replicas: [replica("primary", at: 2.minutes.ago), replica("vectors", at: 1.hour.ago)])

    assert status.ok?, status.problem
    assert_nil status.last_restore
    assert_in_delta 2.minutes.ago, status.replicated_at, 1
  end

  test "without a replica bucket Litestream isn't set up, and no command is run" do
    status = BackupStatus.new(configured: false, process: nil, replicas: [stub_everything("never asked")])

    assert_equal "Litestream is not set up: add litestream.replica_bucket to the credentials", status.problem
    assert_empty status.replicas
    assert_nil status.replicated_at
  end

  test "set up but not running needs attention" do
    status = backup_status(process: nil)

    assert_equal "Litestream is not running, so new changes are not reaching S3", status.problem
  end

  test "the first database with a problem gives the reason" do
    status = backup_status(replicas: [replica("primary"), replica("vectors", problem: "Vectors has not reached S3 yet")])

    assert_equal "Vectors has not reached S3 yet", status.problem
  end

  test "a failed restore check needs attention, with its reason" do
    BackupCheck.create!(kind: "restore", database_name: "primary", ok: true, created_at: 2.months.ago)
    BackupCheck.create!(kind: "restore", database_name: "primary", ok: false, details: "users: restored copy has 5 rows, live has 9")

    assert_equal "Last restore check failed: users: restored copy has 5 rows, live has 9", backup_status.problem
  end

  test "a passed restore check after a failed one is ok again" do
    BackupCheck.create!(kind: "restore", database_name: "primary", ok: false, details: "boom", created_at: 1.month.ago)
    passed = BackupCheck.create!(kind: "restore", database_name: "primary", ok: true, details: "users 9/9")

    status = backup_status
    assert status.ok?
    assert_equal passed, status.last_restore
  end

  test "reads the Litestream process from the gem" do
    Litestream.stubs(:replicate_process).returns({})
    assert_nil BackupStatus.new(configured: true, replicas: []).process

    Litestream.stubs(:replicate_process).returns(RUNNING)
    assert_equal RUNNING, BackupStatus.new(configured: true, replicas: []).process
  end

  test "is set up once the credentials give a replica bucket" do
    Litestream.stubs(:replica_bucket).returns(nil)
    refute BackupStatus.new(process: RUNNING).configured?

    Litestream.stubs(:replica_bucket).returns("abairt-db")
    status = BackupStatus.new(process: RUNNING)
    assert status.configured?
    assert_equal %w[primary vectors], status.replicas.map(&:database)
  end

  private

  def backup_status(process: RUNNING, replicas: [replica("primary"), replica("vectors")])
    BackupStatus.new(configured: true, process: process, replicas: replicas)
  end

  def replica(database, at: 1.minute.ago, problem: nil)
    stub(database, database: database, replicated_at: at, problem: problem)
  end
end
