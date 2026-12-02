require "test_helper"

class DatabaseSnapshotJobTest < ActiveJob::TestCase
  test "snapshots the database it is given" do
    snapshot = mock(call: :result)
    DatabaseSnapshot.expects(:new).with("vectors").returns(snapshot)

    DatabaseSnapshotJob.perform_now("vectors")
  end

  test "a failed snapshot raises out of the job, so Sentry reports it" do
    DatabaseSnapshot.any_instance.stubs(:snapshot).raises(Errno::ENOSPC)

    assert_raises(DatabaseSnapshot::Error) { DatabaseSnapshotJob.perform_now("primary") }
  end

  test "both databases are snapshotted on a schedule" do
    tasks = YAML.load_file(Rails.root.join("config/recurring.yml")).fetch("production").values
    snapshots = tasks.select { it["class"] == "DatabaseSnapshotJob" }

    assert_equal [["primary"], ["vectors"]], snapshots.pluck("args").sort
    restore = tasks.find { it["class"] == "DatabaseRestoreCheckJob" }
    assert_equal "30 0 1 * *", restore["schedule"], "run just after the midnight primary snapshot"
  end
end
