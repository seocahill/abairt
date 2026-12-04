require "test_helper"

class DatabaseRestoreCheckTest < ActiveSupport::TestCase
  # Stands in for Litestream::Commands: `restore` writes the copy that
  # `litestream restore -o <copy>` would, and remembers how it was asked.
  class FakeCommands
    attr_reader :calls

    def initialize(&write)
      @write = write
      @calls = []
    end

    def restore(database, **options)
      @calls << [database, options]
      @write.call(options["-o"])
      ""
    end
  end

  setup do
    @live_path = ReplicaStatus.path_for(:primary)
  end

  test "records an ok row when the restored copy is sound and its counts match live" do
    restores { |copy| copy_live_to(copy) }

    check = DatabaseRestoreCheck.new(commands: @commands).call

    assert check.ok?, check.details
    assert_equal "restore", check.kind
    assert_equal "primary", check.database_name
    assert_includes check.details, "users #{User.count}/#{User.count}"
    assert_includes check.details, "dictionary_entries"
  end

  test "restores the primary database with the litestream gem to a temp file it then removes" do
    restores { |copy| copy_live_to(copy) }

    assert DatabaseRestoreCheck.new(commands: @commands).call.ok?

    database, options = @commands.calls.sole
    assert_equal @live_path.to_s, database
    assert_equal DatabaseRestoreCheck::TIMEOUT, options[:timeout]
    assert_match(/primary\.sqlite3\z/, options["-o"])
    refute File.exist?(options["-o"]), "the restored copy is cleaned up"
  end

  test "records a failed row when live has grown by more than 1% since the copy" do
    restores do |copy|
      copy_live_to(copy)
      SQLite3::Database.new(copy).tap { it.execute("DELETE FROM users") }.close
    end

    check = DatabaseRestoreCheck.new(commands: @commands).call

    refute check.ok?
    assert_match(/users: restored copy has 0 rows, live has \d+/, check.details)
  end

  test "records a failed row when a table is missing from the restored copy" do
    restores do |copy|
      copy_live_to(copy)
      SQLite3::Database.new(copy).tap { it.execute("DROP TABLE versions") }.close
    end

    check = DatabaseRestoreCheck.new(commands: @commands).call

    refute check.ok?
    assert_match(/table versions is missing from the restored copy/, check.details)
  end

  test "records a failed row with Litestream's reason when the restore fails" do
    restores { raise Litestream::Commands::CommandFailedException, "Failed to execute `restore` (exit status 1): Error: bucket required for s3 replica" }

    check = DatabaseRestoreCheck.new(commands: @commands).call

    refute check.ok?
    assert_match(/bucket required for s3 replica/, check.details)
  end

  test "an unexpected error is recorded too, so the dashboard doesn't keep the last tick" do
    restores { |copy| copy_live_to(copy) }
    live = stub
    live.stubs(:with_connection).raises(ActiveRecord::StatementInvalid, "no such table: versions")

    check = DatabaseRestoreCheck.new(commands: @commands, live: live).call

    refute check.ok?
    assert_match(/no such table: versions/, check.details)
  end

  private

  def restores(&write)
    @commands = FakeCommands.new(&write)
  end

  # A consistent copy of the committed test database, as a restore would give.
  def copy_live_to(path)
    SQLite3::Database.new(@live_path.to_s, readonly: true).tap { it.execute("VACUUM INTO ?", [path]) }.close
  end
end
