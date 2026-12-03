require "test_helper"
require "sentry/test_helper"

# Sampling traces (#231) must not stop errors reaching Sentry: they're a
# separate quota and are always sent.
class SentryErrorReportingTest < ActionDispatch::IntegrationTest
  include Sentry::TestHelper

  setup { setup_sentry_test }
  teardown { teardown_sentry_test }

  test "an exception in a controller is reported" do
    ApplicationController.any_instance.stubs(:root_redirect).raises(RuntimeError, "boom from #231")

    assert_raises(RuntimeError) { get "/" }

    event = sentry_events.last
    assert event, "expected Sentry to capture the error"
    assert_equal "RuntimeError", event.exception.values.last.type
    assert_includes event.exception.values.last.value, "boom from #231"
  end
end
