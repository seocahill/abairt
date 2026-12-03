require "test_helper"

class DatabaseRestoreCheckJobTest < ActiveJob::TestCase
  test "a passing check just records its row" do
    DatabaseRestoreCheck.any_instance.stubs(:call).returns(BackupCheck.new(ok: true))

    assert_nothing_raised { DatabaseRestoreCheckJob.perform_now }
  end

  test "a failed check raises with its reason, so Sentry reports it" do
    DatabaseRestoreCheck.any_instance.stubs(:call).returns(BackupCheck.new(ok: false, details: "table versions is missing"))

    error = assert_raises(DatabaseRestoreCheck::Failed) { DatabaseRestoreCheckJob.perform_now }
    assert_equal "table versions is missing", error.message
  end
end
