require "test_helper"

# Runs the Litestream binary that the gem ships (#243), replicating a copy of
# the test database to a folder instead of S3, so ReplicaStatus and
# DatabaseRestoreCheck are proven against real command output.
class LitestreamReplicationTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  setup do
    @dir = Pathname(Dir.mktmpdir("litestream"))
    @path = @dir.join("production.sqlite3")
    SQLite3::Database.new(ReplicaStatus.path_for(:primary).to_s, readonly: true).tap { it.execute("VACUUM INTO ?", [@path.to_s]) }.close
    SQLite3::Database.new(@path.to_s).tap { it.execute("PRAGMA journal_mode = WAL") }.close
    @dir.join("litestream.yml").write({"dbs" => [{"path" => @path.to_s, "replica" => {"type" => "file", "path" => @dir.join("replica").to_s}}]}.to_yaml)
    @config_path = Litestream.config_path
    Litestream.config_path = @dir.join("litestream.yml")
  end

  teardown do
    stop_litestream
    Litestream.config_path = @config_path
    FileUtils.remove_entry(@dir)
  end

  test "a replicated database reads as up to date, and its replica restores and matches live" do
    start_litestream
    replica = wait_for { ReplicaStatus.new(:primary, path: @path).then { it if it.replicated_at } }

    assert_nil replica.problem
    assert_equal "ok", replica.local_status
    assert_operator replica.level0_files, :>=, 1

    check = DatabaseRestoreCheck.new(path: @path).call
    assert check.ok?, check.details
    assert_includes check.details, "users #{User.count}/#{User.count}"
  ensure
    BackupCheck.delete_all
  end

  test "a database Litestream has never run on says so" do
    replica = ReplicaStatus.new(:primary, path: @path)

    assert_equal "Primary: Litestream says “not initialized”", replica.problem
    assert_nil replica.replicated_at
  end

  private

  def start_litestream
    @pid = Process.spawn(Litestream::Commands.executable, "replicate", "-config", Litestream.config_path.to_s, out: File::NULL, err: File::NULL)
  end

  def stop_litestream
    return unless @pid

    Process.kill(:INT, @pid)
    Process.wait(@pid)
  rescue Errno::ESRCH, Errno::ECHILD
  end

  def wait_for(seconds: 15)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
    loop do
      result = yield
      return result if result
      flunk "gave up after #{seconds}s" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
      sleep 0.25
    end
  end
end
