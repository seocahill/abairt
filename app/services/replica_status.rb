# frozen_string_literal: true

# How far Litestream has got with one database (#243), read through the
# litestream gem: `status` reads Litestream's local state beside the database,
# `ltx` lists the files that have reached S3.
#
# Try it from the console:
#   ReplicaStatus.new(:primary).problem        # => nil when S3 is up to date
#   ReplicaStatus.new(:primary).replicated_at  # => when the newest file reached S3
class ReplicaStatus
  # Litestream uploads a change within a second and compacts it within
  # minutes, so a change still missing from S3 after this long isn't going.
  BEHIND_AFTER = 5.minutes
  # Level-0 files are kept 5 minutes and come at most one a second. Far more
  # means compaction is stuck (the gem's README, "Known issues").
  STUCK_LEVEL0_FILES = 1_000
  # Seconds for one command; `ltx` asks S3.
  TIMEOUT = 15

  attr_reader :database

  def self.path_for(database)
    config = ActiveRecord::Base.configurations.configs_for(env_name: Rails.env, name: database.to_s)
    Rails.root.join(config.database)
  end

  def initialize(database, path: self.class.path_for(database), commands: Litestream::Commands)
    @database = database.to_s
    @path = Pathname(path)
    @commands = commands
  end

  # "ok", or what Litestream says is wrong locally, such as "no database".
  def local_status
    status&.fetch("status", nil)
  end

  def replicated_at
    files.map { Time.iso8601(it["timestamp"]) }.max
  end

  def level0_files
    files.count { it["level"].zero? }
  end

  # The last write to the database or its WAL.
  def written_at
    [@path, Pathname("#{@path}-wal")].select(&:exist?).map(&:mtime).max
  end

  def error
    status
    files
    @error
  end

  def problem
    return "#{name}: #{error}" if error
    return "#{name}: Litestream says “#{local_status}”" unless local_status == "ok"
    return "#{name} has not reached S3 yet" unless replicated_at

    behind || stuck
  end

  private

  def name
    database.capitalize
  end

  def behind
    return unless written_at && written_at > replicated_at + BEHIND_AFTER

    "#{name}: changes since #{replicated_at.utc.strftime("%-d %b %H:%M")} UTC have not reached S3"
  end

  def stuck
    "#{name}: #{level0_files} level-0 files in S3, compaction looks stuck" if level0_files > STUCK_LEVEL0_FILES
  end

  def status
    return @status if defined?(@status)

    @status = command { @commands.status(@path.to_s, json: true, timeout: TIMEOUT)&.first }
  end

  def files
    return @files if defined?(@files)

    @files = command { @commands.ltx(@path.to_s, :json => true, "--level" => "all", :timeout => TIMEOUT) } || []
  end

  # A failed command is a reason to show, not a page error.
  def command
    yield
  rescue => e
    @error ||= e.message
    nil
  end
end
