require "test_helper"

class DatabaseSnapshotTest < ActiveSupport::TestCase
  setup do
    @dir = Pathname(Dir.mktmpdir("snapshots"))
  end

  teardown do
    FileUtils.remove_entry(@dir)
  end

  test "snapshots the primary database into a verified, checksummed file" do
    result = DatabaseSnapshot.new(:primary, directory: @dir).call

    assert_equal :primary, result.database
    assert_match(/\Aprimary-\d{8}T\d{9}Z\.sqlite3\z/, result.path.basename.to_s)
    assert_equal result.path.size, result.bytes
    assert_equal "ok", integrity_of(result.path)
    assert_equal User.count, SQLite3::Database.new(result.path.to_s, readonly: true).get_first_value("SELECT COUNT(*) FROM users")

    checksum = File.read("#{result.path}.sha256")
    assert_equal "#{Digest::SHA256.file(result.path).hexdigest}  #{result.path.basename}\n", checksum
    assert_empty Dir.glob(@dir.join("*.partial"))

    check = BackupCheck.snapshots.newest_first.first
    assert check.ok?
    assert_equal "primary", check.database_name
    assert_includes check.details, result.path.basename.to_s
  end

  test "snapshots the vectors database even when it holds no embeddings" do
    result = DatabaseSnapshot.new(:vectors, directory: @dir).call

    assert_match(/\Avectors-/, result.path.basename.to_s)
    assert_equal "ok", integrity_of(result.path)
  end

  test "a snapshot taken while another connection keeps writing is consistent" do
    source = @dir.join("live.sqlite3")
    seed(source, rows: 20_000)
    # Another process, like Puma writing while Solid Queue snapshots. Capped,
    # so it can never run away with the disk.
    writer = fork do
      db = SQLite3::Database.new(source.to_s)
      db.busy_timeout = 5_000
      2_000.times { db.transaction { 50.times { db.execute("INSERT INTO items (body) VALUES (?)", ["x" * 500]) } } }
      exit!(0)
    end
    sleep 0.2

    results = Array.new(3) { DatabaseSnapshot.new(:live, source: source, directory: @dir.join("out")).call }

    counts = results.map do |result|
      assert_equal "ok", integrity_of(result.path)
      SQLite3::Database.new(result.path.to_s, readonly: true).get_first_value("SELECT COUNT(*) FROM items")
    end
    assert(counts.all? { it % 50 == 0 }, "a snapshot caught half a transaction: #{counts}")
    assert_operator counts.first, :>, 20_000, "the writer never got a write in before the snapshot"
  ensure
    Process.kill(:KILL, writer) if writer
    Process.wait(writer) if writer
  end

  test "keeps only the newest three snapshots per database" do
    4.times { DatabaseSnapshot.new(:primary, directory: @dir).call }
    DatabaseSnapshot.new(:vectors, directory: @dir).call

    primaries = DatabaseSnapshot.snapshots(:primary, directory: @dir)
    assert_equal 3, primaries.size
    assert_equal 3, Dir.glob(@dir.join("primary-*.sha256")).size
    assert_equal 1, DatabaseSnapshot.snapshots(:vectors, directory: @dir).size
    assert_equal 4, BackupCheck.snapshots.where(database_name: "primary", ok: true).count
  end

  test "an unwritable directory raises and records the failure" do
    blocker = @dir.join("not-a-directory").tap { it.write("") }

    error = assert_raises(DatabaseSnapshot::Error) { DatabaseSnapshot.new(:primary, directory: blocker.join("backups")).call }

    assert_match(/primary snapshot failed/, error.message)
    check = BackupCheck.snapshots.newest_first.first
    refute check.ok?
    assert_equal "primary", check.database_name
  end

  test "a copy that fails its integrity check raises, and is not left behind" do
    SQLite3::Database.any_instance.stubs(:get_first_value).with("PRAGMA integrity_check").returns("*** in database main ***\nPage 7: never used")

    error = assert_raises(DatabaseSnapshot::Error) { DatabaseSnapshot.new(:primary, directory: @dir).call }

    assert_match(/integrity check failed/, error.message)
    assert_empty Dir.glob(@dir.join("*"))
    assert_match(/integrity check failed/, BackupCheck.snapshots.newest_first.first.details)
  end

  test "stops with a clear message when the volume is short on space" do
    df = "Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/vda 1000 999 1 99% /rails/storage\n"
    Open3.stubs(:capture2).with("df", "-Pk", @dir.to_s).returns([df, stub(success?: true)])

    error = assert_raises(DatabaseSnapshot::Error) { DatabaseSnapshot.new(:primary, directory: @dir).call }

    assert_match(/not enough space .* needs about .*, 1 KB free/, error.message)
    assert_empty Dir.glob(@dir.join("*"))
  end

  test "a database that isn't configured raises" do
    assert_raises(DatabaseSnapshot::Error) { DatabaseSnapshot.new(:nonsense, directory: @dir) }
  end

  private

  def integrity_of(path)
    SQLite3::Database.new(path.to_s, readonly: true).get_first_value("PRAGMA integrity_check")
  end

  def seed(path, rows:)
    db = SQLite3::Database.new(path.to_s)
    db.execute("PRAGMA journal_mode = WAL")
    db.execute("CREATE TABLE items (id INTEGER PRIMARY KEY, body TEXT)")
    db.transaction { (rows / 50).times { 50.times { db.execute("INSERT INTO items (body) VALUES (?)", ["x" * 500]) } } }
  ensure
    db&.close
  end
end
