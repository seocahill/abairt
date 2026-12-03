# frozen_string_literal: true

# What /up checks (#231): every SQLite database answers a read. Redis only
# backs the cache and Action Cable, so a Redis failure is logged, not fatal.
# Nothing is written.
#
#   HealthCheck.call # => true, or raises
class HealthCheck
  DATABASES = {primary: ApplicationRecord, queue: SolidQueue::Record, vectors: VectorsRecord}.freeze

  def self.call
    new.call
  end

  def call
    DATABASES.each_value { |record| record.with_connection { |connection| connection.select_value("SELECT 1") } }
    ping_cache
    true
  end

  private

  def ping_cache
    return unless Rails.cache.respond_to?(:redis)

    Rails.cache.redis.with(&:ping)
  rescue => error
    Rails.logger.warn("[health] cache unreachable: #{error.class}: #{error.message}")
  end
end
