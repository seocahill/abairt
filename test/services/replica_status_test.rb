require "test_helper"

class ReplicaStatusTest < ActiveSupport::TestCase
  setup do
    @dir = Pathname(Dir.mktmpdir("replica-status"))
    @path = @dir.join("production.sqlite3").tap { it.write("") }
    @commands = stub("Litestream::Commands")
  end

  teardown do
    FileUtils.remove_entry(@dir)
  end

  test "up to date: the newest write has reached S3" do
    travel_to Time.utc(2026, 12, 4, 9, 30) do
      touch(@path, 1.minute.ago)
      litestream(status: "ok", files: [ltx(0, 3.minutes.ago), ltx(0, 1.minute.ago)])

      replica = ReplicaStatus.new(:primary, path: @path, commands: @commands)

      assert_nil replica.problem
      assert_equal "ok", replica.local_status
      assert_equal 1.minute.ago, replica.replicated_at
      assert_equal 2, replica.level0_files
    end
  end

  test "a write that hasn't reached S3 after 5 minutes needs attention" do
    travel_to Time.utc(2026, 12, 4, 9, 30) do
      litestream(status: "ok", files: [ltx(0, 20.minutes.ago)])
      touch(@path, 16.minutes.ago)
      assert_nil replica.problem, "4 minutes after the newest file in S3: still within the grace"

      touch(@path, 14.minutes.ago)
      assert_equal "Primary: changes since 4 Dec 09:10 UTC have not reached S3", replica.problem
    end
  end

  test "a write in the WAL counts as a write" do
    travel_to Time.utc(2026, 12, 4, 9, 30) do
      litestream(status: "ok", files: [ltx(0, 20.minutes.ago)])
      touch(@path, 1.hour.ago)
      Pathname("#{@path}-wal").tap { it.write("") }.then { touch(it, Time.current) }

      assert_equal Time.current, replica.written_at
      assert_match(/have not reached S3/, replica.problem)
    end
  end

  test "an idle database is fine however old its newest file is, since Litestream keeps the newest level-0 file" do
    travel_to Time.utc(2026, 12, 4, 9, 30) do
      touch(@path, 3.days.ago)
      litestream(status: "ok", files: [ltx(0, 3.days.ago)])

      assert_nil replica.problem
    end
  end

  test "a database with nothing in S3 needs attention" do
    litestream(status: "ok", files: [])

    assert_equal "Primary has not reached S3 yet", replica.problem
  end

  test "Litestream's own complaint about the database is shown" do
    litestream(status: "no database", files: [])

    assert_equal "Primary: Litestream says “no database”", replica.problem
  end

  test "a database missing from Litestream's config says so" do
    @commands.stubs(:status).returns([])
    @commands.stubs(:ltx).returns([])

    assert_equal "Primary is not in Litestream's config", replica.problem
  end

  test "older level-0 files left behind mean compaction is stuck" do
    travel_to Time.utc(2026, 12, 4, 9, 30) do
      touch(@path, 1.minute.ago)
      litestream(status: "ok", files: [ltx(0, 14.minutes.ago), ltx(0, 1.minute.ago)])
      assert_nil replica.problem, "within the 5-minute retention plus slack"

      litestream(status: "ok", files: [ltx(0, 2.hours.ago), ltx(0, 16.minutes.ago), ltx(0, 1.minute.ago)])
      assert_equal "Primary: 2 level-0 files in S3 are over 15 minutes old, compaction looks stuck", replica.problem
    end
  end

  test "a failed command is the reason shown, not an error on the page" do
    @commands.stubs(:status).returns([{"status" => "ok"}])
    @commands.stubs(:ltx).raises(Litestream::Commands::CommandTimeoutException, "Failed to execute `ltx`: timed out after 15 seconds")

    assert_equal "Primary: Failed to execute `ltx`: timed out after 15 seconds", replica.problem
    assert_nil replica.replicated_at
    assert_equal 0, replica.level0_files
  end

  test "asks Litestream once per command, with a timeout" do
    @commands.expects(:status).with(@path.to_s, json: true, timeout: ReplicaStatus::TIMEOUT).once.returns([{"status" => "ok"}])
    @commands.expects(:ltx).with(@path.to_s, :json => true, "--level" => "0", :timeout => ReplicaStatus::TIMEOUT).once.returns([ltx(0, Time.current)])

    replica.tap(&:problem).tap(&:replicated_at).level0_files
  end

  test "finds each database from database.yml" do
    assert_equal Rails.root.join("storage/test.sqlite3"), ReplicaStatus.path_for(:primary)
    assert_equal Rails.root.join("storage/vectors_test.sqlite3"), ReplicaStatus.path_for(:vectors)
  end

  private

  def touch(path, at)
    File.utime(at.to_time, at.to_time, path)
  end

  def replica
    ReplicaStatus.new(:primary, path: @path, commands: @commands)
  end

  def litestream(status:, files:)
    @commands.stubs(:status).returns([{"database" => @path.to_s, "status" => status, "local_txid" => "000000000000000a", "wal_size" => "21 kB"}])
    @commands.stubs(:ltx).returns(files)
  end

  # One file as `litestream ltx -json` lists it.
  def ltx(level, at)
    {"level" => level, "min_txid" => "0000000000000001", "max_txid" => "000000000000000a", "size" => 567, "timestamp" => at.utc.iso8601}
  end
end
