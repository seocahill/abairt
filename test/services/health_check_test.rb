require "test_helper"

class HealthCheckTest < ActiveSupport::TestCase
  test "passes when every database answers" do
    assert HealthCheck.call
  end

  test "raises when a database can't answer" do
    VectorsRecord.stubs(:with_connection).raises(ActiveRecord::ConnectionNotEstablished, "vectors gone")

    assert_raises(ActiveRecord::ConnectionNotEstablished) { HealthCheck.call }
  end

  test "raises when a database is an empty file" do
    connection = mock("connection")
    connection.expects(:select_value).with(HealthCheck::PROBE).raises(ActiveRecord::StatementInvalid, "no such table: schema_migrations")
    VectorsRecord.stubs(:with_connection).yields(connection)

    assert_raises(ActiveRecord::StatementInvalid) { HealthCheck.call }
  end

  test "only logs when the Redis cache can't be reached" do
    redis = Object.new
    def redis.with = raise(Redis::CannotConnectError, "redis down")
    Rails.cache.stubs(:redis).returns(redis)
    Rails.logger.expects(:warn).with(includes("cache unreachable"))

    assert HealthCheck.call
  end

  test "pings Redis when the cache is Redis" do
    redis = mock("redis")
    redis.expects(:ping).returns("PONG")
    pool = Object.new
    pool.define_singleton_method(:with) { |&block| block.call(redis) }
    Rails.cache.stubs(:redis).returns(pool)

    assert HealthCheck.call
  end
end
