# frozen_string_literal: true

# Proves the primary database's Litestream replica would restore (#230, #243):
# restores the newest state from S3 to a temp file with the litestream gem,
# checks its integrity, and compares row counts on the tables that matter with
# the live database. Live can only grow while the restore runs, so the copy may
# not exceed live and must hold at least MIN_SHARE of it.
#
# Try it from the console:
#   DatabaseRestoreCheck.new.call  # => #<BackupCheck kind: "restore", ok: true, …>
class DatabaseRestoreCheck
  TABLES = %w[dictionary_entries voice_recordings users versions].freeze
  MIN_SHARE = 0.99
  # Seconds; the restore downloads the whole database from S3.
  TIMEOUT = 30.minutes.to_i

  class Failed < StandardError; end

  def initialize(path: ReplicaStatus.path_for(:primary), live: ApplicationRecord, commands: Litestream::Commands)
    @path = path
    @live = live
    @commands = commands
  end

  def call
    record(true, verify.join(", "))
  rescue => e
    record(false, e.message)
  end

  private

  def verify
    Dir.mktmpdir("restore-check") do |dir|
      copy = File.join(dir, "primary.sqlite3")
      @commands.restore(@path.to_s, "-o" => copy, :timeout => TIMEOUT)
      db = SQLite3::Database.new(copy, readonly: true)
      verify_integrity!(db)
      TABLES.map { compare_count(db, it) }
    ensure
      db&.close
    end
  end

  def verify_integrity!(db)
    result = db.get_first_value("PRAGMA integrity_check")
    raise Failed, "restored copy failed its integrity check: #{result}" unless result == "ok"
  end

  def compare_count(db, table)
    raise Failed, "table #{table} is missing from the restored copy" unless db.get_first_value("SELECT 1 FROM sqlite_schema WHERE type = 'table' AND name = ?", [table])

    restored = db.get_first_value(%(SELECT COUNT(*) FROM "#{table}"))
    live = @live.with_connection { it.select_value(%(SELECT COUNT(*) FROM "#{table}")) }
    raise Failed, "#{table}: restored copy has #{restored} rows, live has #{live}" unless restored.between?(live * MIN_SHARE, live)

    "#{table} #{restored}/#{live}"
  end

  def record(ok, details)
    BackupCheck.create!(kind: "restore", database_name: "primary", ok: ok, details: details)
  end
end
