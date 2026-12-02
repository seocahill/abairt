# frozen_string_literal: true

require "open3"

# A consistent copy of one SQLite database, verified and checksummed (#230).
#
# A plain `cp` of a live WAL database can catch the file and its WAL at
# different moments. `VACUUM INTO` writes a transactionally consistent copy
# while Rails and Solid Queue keep reading and writing. It runs on a separate
# read-only connection to the same file, so it never ties up the app's pool or
# meets an open transaction.
#
# Try it from the console:
#   DatabaseSnapshot.new(:primary).call
#   # => #<data DatabaseSnapshot::Result database=:primary, path=…/storage/backups/primary-….sqlite3, …>
#
# Files land in storage/backups/ as <database>-<UTC time>.sqlite3 with a
# <file>.sha256 beside it (sha256sum -c format). The checksum is written last,
# so a file without one is unfinished; the backup container uploads only
# checksummed snapshots. The newest KEEP per database stay on the volume.
class DatabaseSnapshot
  DIRECTORY = Rails.root.join("storage/backups")
  KEEP = 3
  # VACUUM INTO writes about the size of the live database; keep this much
  # headroom on top so a snapshot never fills the volume.
  HEADROOM = 1.1

  Result = Data.define(:database, :path, :bytes, :duration)

  class Error < StandardError; end

  def self.source_for(database)
    config = ActiveRecord::Base.configurations.configs_for(env_name: Rails.env, name: database.to_s)
    raise Error, "No #{database} database is configured for #{Rails.env}" unless config

    Rails.root.join(config.database)
  end

  def self.snapshots(database, directory: DIRECTORY)
    Dir.glob(Pathname(directory).join("#{database}-*.sqlite3")).sort.map { Pathname(it) }
  end

  def initialize(database, source: self.class.source_for(database), directory: DIRECTORY, keep: KEEP)
    @database = database.to_sym
    @source = Pathname(source)
    @directory = Pathname(directory)
    @keep = keep
  end

  def call
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    path = snapshot
    result = Result.new(@database, path, path.size, (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).round(2))
    record(true, "#{path.basename}, #{ActiveSupport::NumberHelper.number_to_human_size(result.bytes)} in #{result.duration}s")
    result
  rescue => e
    record(false, e.message)
    raise Error, "#{@database} snapshot failed: #{e.message}"
  end

  private

  def snapshot
    @directory.mkpath
    ensure_free_space!
    partial = @directory.join("#{@database}-#{Time.now.utc.strftime("%Y%m%dT%H%M%S%LZ")}.sqlite3.partial")
    copy_to(partial)
    verify!(partial)
    final = Pathname(partial.to_s.delete_suffix(".partial"))
    partial.rename(final)
    write_checksum(final)
    prune
    final
  ensure
    partial&.delete if partial&.exist?
  end

  def copy_to(path)
    raise Error, "#{@source} does not exist" unless @source.exist?

    with_database(@source) { it.execute("VACUUM INTO ?", [path.to_s]) }
  end

  def verify!(path)
    result = with_database(path) { it.get_first_value("PRAGMA integrity_check") }
    raise Error, "integrity check failed: #{result}" unless result == "ok"
  end

  def with_database(path)
    db = SQLite3::Database.new(path.to_s, readonly: true)
    db.busy_timeout = 5_000
    yield db
  ensure
    db&.close
  end

  def write_checksum(path)
    checksum = Pathname("#{path}.sha256")
    Pathname("#{checksum}.partial").tap { it.write("#{Digest::SHA256.file(path).hexdigest}  #{path.basename}\n") }.rename(checksum)
  end

  def prune
    self.class.snapshots(@database, directory: @directory).reverse.drop(@keep).each do |old|
      old.delete
      Pathname("#{old}.sha256").delete if File.exist?("#{old}.sha256")
    end
  end

  def ensure_free_space!
    needed = (live_bytes * HEADROOM).ceil
    available = free_bytes
    return if available >= needed

    raise Error, "not enough space in #{@directory}: needs about #{human(needed)}, #{human(available)} free"
  end

  def live_bytes
    [@source, Pathname("#{@source}-wal")].sum { it.exist? ? it.size : 0 }
  end

  # Ruby has no statvfs; df -Pk is POSIX and in every image we run.
  def free_bytes
    output, status = Open3.capture2("df", "-Pk", @directory.to_s)
    raise Error, "could not read free space for #{@directory}" unless status.success?

    output.lines.last.split[3].to_i * 1024
  end

  def human(bytes)
    ActiveSupport::NumberHelper.number_to_human_size(bytes)
  end

  def record(ok, details)
    BackupCheck.create!(kind: "snapshot", database_name: @database.to_s, ok: ok, details: details)
  end
end
