# frozen_string_literal: true

# What the admin backup card and page say (#243): whether Litestream is set up
# and running, how far each database's replica has got, how the last monthly
# restore check went, and the reason if something needs attention.
#
#   BackupStatus.new.problem   # => nil when all is well
#   BackupStatus.new.replicas  # => [#<ReplicaStatus database="primary">, …]
class BackupStatus
  DATABASES = %w[primary vectors].freeze

  # process: {pid:, status:, started:} of the `litestream replicate` that Puma
  # runs, or nil when it isn't running.
  def initialize(configured: Litestream.replica_bucket.present?, process: Litestream.replicate_process.presence,
    replicas: DATABASES.map { ReplicaStatus.new(it) })
    @configured = configured
    @process = process
    @replicas = replicas
  end

  attr_reader :process

  def configured?
    @configured
  end

  def replicas
    configured? ? @replicas : []
  end

  # The newest file in S3 across every database: the time the card shows.
  def replicated_at
    replicas.filter_map(&:replicated_at).max
  end

  def last_restore
    return @last_restore if defined?(@last_restore)

    @last_restore = BackupCheck.restores.newest_first.first
  end

  def problem
    not_configured || not_running || failed_replica || failed_restore
  end

  def ok?
    problem.nil?
  end

  private

  def not_configured
    "Litestream is not set up: add litestream.replica_bucket to the credentials" unless configured?
  end

  def not_running
    "Litestream is not running, so new changes are not reaching S3" unless process
  end

  def failed_replica
    replicas.lazy.filter_map(&:problem).first
  end

  def failed_restore
    "Last restore check failed: #{last_restore.details}" if last_restore && !last_restore.ok?
  end
end
