# frozen_string_literal: true

# Proves the newest primary snapshot would restore (#230): copies it to a temp
# file, checks its checksum and integrity, and compares row counts on the
# tables that matter with the live database. Live only grows between a
# snapshot and the check, so the snapshot may not exceed live and must hold at
# least MIN_SHARE of it.
#
# Try it from the console:
#   DatabaseRestoreCheck.new.call  # => #<BackupCheck kind: "restore", ok: true, …>
class DatabaseRestoreCheck
  TABLES = %w[dictionary_entries voice_recordings users versions].freeze
  MIN_SHARE = 0.99

  class Failed < StandardError; end

  def initialize(directory: DatabaseSnapshot::DIRECTORY, live: ApplicationRecord)
    @directory = directory
    @live = live
  end

  def call
    record(true, "#{snapshot.basename}: #{verify.join(", ")}")
  rescue Failed, SQLite3::Exception, SystemCallError => e
    record(false, e.message)
  end

  private

  def snapshot
    @snapshot ||= DatabaseSnapshot.snapshots(:primary, directory: @directory).reverse.find { File.exist?("#{it}.sha256") } ||
      raise(Failed, "No primary snapshot found in #{@directory}")
  end

  def verify
    verify_checksum!
    Tempfile.create(["restore-check", ".sqlite3"]) do |copy|
      FileUtils.cp(snapshot, copy.path)
      db = SQLite3::Database.new(copy.path, readonly: true)
      verify_integrity!(db)
      TABLES.map { compare_count(db, it) }
    ensure
      db&.close
    end
  end

  def verify_checksum!
    expected = File.read("#{snapshot}.sha256").split.first
    raise Failed, "#{snapshot.basename}: checksum does not match" unless Digest::SHA256.file(snapshot).hexdigest == expected
  end

  def verify_integrity!(db)
    result = db.get_first_value("PRAGMA integrity_check")
    raise Failed, "#{snapshot.basename}: integrity check failed: #{result}" unless result == "ok"
  end

  def compare_count(db, table)
    raise Failed, "#{snapshot.basename}: table #{table} is missing" unless db.get_first_value("SELECT 1 FROM sqlite_schema WHERE type = 'table' AND name = ?", [table])

    restored = db.get_first_value(%(SELECT COUNT(*) FROM "#{table}"))
    live = @live.with_connection { it.select_value(%(SELECT COUNT(*) FROM "#{table}")) }
    raise Failed, "#{table}: snapshot has #{restored} rows, live has #{live}" unless restored.between?(live * MIN_SHARE, live)

    "#{table} #{restored}/#{live}"
  end

  def record(ok, details)
    BackupCheck.create!(kind: "restore", database_name: "primary", ok: ok, details: details)
  end
end
