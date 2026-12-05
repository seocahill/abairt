require "test_helper"

class DatabaseSnapshotJobTest < ActiveJob::TestCase
  test "snapshots the database it is given" do
    snapshot = mock(call: :result)
    DatabaseSnapshot.expects(:new).with("primary").returns(snapshot)

    DatabaseSnapshotJob.perform_now("primary")
  end

  test "a failed snapshot raises out of the job, so Sentry reports it" do
    DatabaseSnapshot.any_instance.stubs(:snapshot).raises(Errno::ENOSPC)

    assert_raises(DatabaseSnapshot::Error) { DatabaseSnapshotJob.perform_now("primary") }
  end

  test "only the primary database is snapshotted on a schedule: vectors is rebuilt from it" do
    tasks = YAML.load_file(Rails.root.join("config/recurring.yml")).fetch("production").values
    snapshots = tasks.select { it["class"] == "DatabaseSnapshotJob" }

    assert_equal [["primary"]], snapshots.pluck("args")
    restore = tasks.find { it["class"] == "DatabaseRestoreCheckJob" }
    assert_equal "30 0 1 * *", restore["schedule"], "run just after the midnight primary snapshot"
  end
end
