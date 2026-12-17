# frozen_string_literal: true

require "openapi_first"

# Contract tests for the public API (#282): every request a test makes to a
# documented /api path, and the response to it, is checked against
# config/openapi.yaml, so a serializer or controller can't drift from the
# document. A full run also fails unless every documented success (2xx)
# response was exercised at least once.
module ApiContract
  DOCUMENT = Rails.root.join("config/openapi.yaml").to_s
  TESTS = Rails.root.join("test/controllers/api/**/*_test.rb").to_s

  # Left out of the public document on purpose: the document itself, the docs
  # page, and internal endpoints (see the comment at the top of the document).
  UNDOCUMENTED = %r{\A/api/(openapi|docs|text_to_speech|telegram/webhook|voice_recordings/[^/]+/diarization_webhook)\b}

  def self.public_api?(path) = path.start_with?("/api/") && !path.match?(UNDOCUMENTED)

  # Coverage only means something once every API test has run, so running a
  # single file, a line, or only the tests matching a name doesn't fail for
  # want of the others.
  def self.ran(test) = ran_tests << [test.class.name, test.name]

  def self.ran_tests = @ran_tests ||= Set.new

  def self.whole_api_tested?
    api_tests = Minitest::Runnable.runnables.select { |runnable| runnable.name.to_s.start_with?("Api::") }
    Dir[TESTS].all? { |file| $LOADED_FEATURES.include?(file) } &&
      ran_tests.size == api_tests.sum { |runnable| runnable.runnable_methods.size }
  end

  def self.check_coverage!
    return unless whole_api_tested?

    coverage = OpenapiFirst::Test::Coverage.result.coverage
    return if coverage >= 100

    OpenapiFirst::Test.report_coverage(reporter: OpenapiFirst::Test::Coverage::TerminalReporter)
    warn "API contract: #{coverage.round(1)}% of the documented success responses were exercised; every one needs a test."
    exit 2
  end
end

OpenapiFirst::Test.setup do |test|
  test.register(ApiContract::DOCUMENT)
  test.observe(Rails.application)
  # Checked after the run by ApiContract.check_coverage! instead: the gem's own
  # check runs at exit before Minitest has run any tests.
  test.report_coverage = false
  test.skip_response_coverage { |response| !response.status.start_with?("2") }
  test.ignore_request_error { |request| !ApiContract.public_api?(request.path) }
  test.ignore_response_error { |_response, request| !ApiContract.public_api?(request.path) }
end

ActionDispatch::IntegrationTest.setup { ApiContract.ran(self) if self.class.name.start_with?("Api::") }
Minitest.after_run { ApiContract.check_coverage! }
