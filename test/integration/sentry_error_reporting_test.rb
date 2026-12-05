require "test_helper"
require "sentry/test_helper"

# Sampling traces (#231) must not stop errors reaching Sentry: they're a
# separate quota and are always sent.
class SentryErrorReportingTest < ActionDispatch::IntegrationTest
  include Sentry::TestHelper

  setup { setup_sentry_test }
  teardown { teardown_sentry_test }

  test "an exception in a controller is reported" do
    assert_error_reported
  end

  # The request's own trace is sent too when it is sampled, so the error is
  # found by type rather than by position.
  test "an exception in a controller is reported when its request is also traced" do
    SentryTraceSampler.stubs(:call).returns(1.0)

    assert_error_reported
  end

  private

  def assert_error_reported
    ApplicationController.any_instance.stubs(:root_redirect).raises(RuntimeError, "boom from #231")

    assert_raises(RuntimeError) { get "/" }

    event = sentry_events.grep(Sentry::ErrorEvent).last
    assert event, "expected Sentry to capture the error"
    assert_equal "RuntimeError", event.exception.values.last.type
    assert_includes event.exception.values.last.value, "boom from #231"
  end
end
