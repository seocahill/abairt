require "test_helper"

class HealthControllerTest < ActionDispatch::IntegrationTest
  test "/up is green when every database answers" do
    get "/up"

    assert_response :ok
    assert_includes response.body, "green"
  end

  test "/up is red when the vectors database raises" do
    VectorsRecord.stubs(:with_connection).raises(ActiveRecord::ConnectionNotEstablished, "vectors gone")

    get "/up"

    assert_response :internal_server_error
    assert_includes response.body, "red"
  end

  test "/up is red when the queue database raises" do
    SolidQueue::Record.stubs(:with_connection).raises(SQLite3::CantOpenException, "unable to open database file")

    get "/up"

    assert_response :internal_server_error
  end

  test "/up only reads" do
    queries = []
    # A database first touched in this test also logs its connection setup
    # (SCHEMA) and the test's own transaction (TRANSACTION), depending on test
    # order. Neither comes from /up.
    callback = ->(*, payload) { queries << payload[:sql] unless payload[:name].in?(%w[SCHEMA TRANSACTION]) }

    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { get "/up" }

    assert_equal [HealthCheck::PROBE] * 3, queries
  end
end
