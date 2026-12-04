# frozen_string_literal: true

# How far Litestream has got with one database (#243), read through the
# litestream gem: `status` reads Litestream's local state beside the database,
# `ltx` lists the level-0 files that have reached S3.
#
# Only level 0 is listed: it stays small, since Litestream deletes level-0
# files 5 minutes after compacting them, but always keeps the newest, so its
# newest file is the newest change in S3. Higher levels are kept for the whole
# 30-day retention and would make every listing slower.
#
# Try it from the console:
#   ReplicaStatus.new(:primary).problem        # => nil when S3 is up to date
#   ReplicaStatus.new(:primary).replicated_at  # => when the newest file reached S3
class ReplicaStatus
  # Litestream uploads a change within a second and compacts it within
  # minutes, so a change still missing from S3 after this long isn't going.
  BEHIND_AFTER = 5.minutes
  # Level-0 files other than the newest are deleted 5 minutes after they are
  # compacted. One much older means compaction is stuck (the gem's README,
  # "Known issues").
  STUCK_AFTER = 15.minutes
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
    files.size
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
    return "#{name} is not in Litestream's config" unless local_status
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
    stale = files.sort_by { it["timestamp"] }[0...-1].count { Time.iso8601(it["timestamp"]) < STUCK_AFTER.ago }
    "#{name}: #{stale} level-0 files in S3 are over 15 minutes old, compaction looks stuck" if stale.positive?
  end

  def status
    return @status if defined?(@status)

    @status = command { @commands.status(@path.to_s, json: true, timeout: TIMEOUT)&.first }
  end

  def files
    return @files if defined?(@files)

    @files = command { @commands.ltx(@path.to_s, :json => true, "--level" => "0", :timeout => TIMEOUT) } || []
  end

  # A failed command is a reason to show, not a page error.
  def command
    yield
  rescue => e
    @error ||= e.message
    nil
  end
end
