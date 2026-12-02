require "test_helper"

class DatabaseRestoreCheckTest < ActiveSupport::TestCase
  setup do
    @dir = Pathname(Dir.mktmpdir("snapshots"))
  end

  teardown do
    FileUtils.remove_entry(@dir)
  end

  test "records an ok row when the newest snapshot restores and its counts match live" do
    DatabaseSnapshot.new(:primary, directory: @dir).call

    check = DatabaseRestoreCheck.new(directory: @dir).call

    assert check.ok?, check.details
    assert_equal "restore", check.kind
    assert_equal "primary", check.database_name
    assert_includes check.details, "users #{User.count}/#{User.count}"
    assert_includes check.details, "dictionary_entries"
  end

  test "records a failed row when live has grown by more than 1% since the snapshot" do
    DatabaseSnapshot.new(:primary, directory: @dir).call
    User.create!(name: "New listener", email: "new-listener@example.com", password: "secret-password")

    check = DatabaseRestoreCheck.new(directory: @dir).call

    refute check.ok?
    assert_match(/users: snapshot has \d+ rows, live has \d+/, check.details)
  end

  test "records a failed row when a table is missing from the snapshot" do
    path = DatabaseSnapshot.new(:primary, directory: @dir).call.path
    SQLite3::Database.new(path.to_s).tap { it.execute("DROP TABLE versions") }.close
    path.sub_ext(".sqlite3.sha256").write("#{Digest::SHA256.file(path).hexdigest}  #{path.basename}\n")

    check = DatabaseRestoreCheck.new(directory: @dir).call

    refute check.ok?
    assert_match(/table versions is missing/, check.details)
  end

  test "records a failed row when the snapshot no longer matches its checksum" do
    path = DatabaseSnapshot.new(:primary, directory: @dir).call.path
    File.open(path, "ab") { it.write("tampered") }

    check = DatabaseRestoreCheck.new(directory: @dir).call

    refute check.ok?
    assert_match(/checksum does not match/, check.details)
  end

  test "records a failed row when there is no snapshot" do
    check = DatabaseRestoreCheck.new(directory: @dir).call

    refute check.ok?
    assert_match(/No primary snapshot found/, check.details)
  end

  test "an unexpected error is recorded too, so the dashboard doesn't keep the last tick" do
    DatabaseSnapshot.new(:primary, directory: @dir).call
    live = stub
    live.stubs(:with_connection).raises(ActiveRecord::StatementInvalid, "no such table: versions")

    check = DatabaseRestoreCheck.new(directory: @dir, live: live).call

    refute check.ok?
    assert_match(/no such table: versions/, check.details)
  end

  test "ignores an unfinished snapshot that has no checksum yet" do
    DatabaseSnapshot.new(:primary, directory: @dir).call
    @dir.join("primary-29991231T000000000Z.sqlite3").write("half written")

    assert DatabaseRestoreCheck.new(directory: @dir).call.ok?
  end
end
