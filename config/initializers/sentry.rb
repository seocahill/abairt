# frozen_string_literal: true

# The Docker image build runs rake tasks (assets:precompile) in production mode
# with SECRET_KEY_BASE_DUMMY set. A build must never depend on reaching Sentry,
# so reporting, log forwarding and the logger patch are all off there.
image_build = ENV["SECRET_KEY_BASE_DUMMY"].present?

Sentry.init do |config|
  config.dsn = "https://b1cdd0ff95a74762b72596ab58013b93@o353348.ingest.sentry.io/5656899"
  config.breadcrumbs_logger = [:active_support_logger, :http_logger]

  config.max_breadcrumbs = 5
  # Per-request and per-job trace rates live in SentryTraceSampler (#231).
  # Called at request time, so the autoloaded class is never touched while
  # the app boots.
  config.traces_sampler = ->(context) { SentryTraceSampler.call(context) }
  config.enabled_environments = image_build ? [] : %w[production]
  config.excluded_exceptions += ["Pagy::OptionError"]
  # Sentry 7 sends logs by default (enable_logs is gone) but leaves Rails
  # structured logging off since 7.1, so it is switched on here as before.
  config.rails.structured_logging.enabled = !image_build
  config.rails.structured_logging.subscribers = {
    action_controller: Sentry::Rails::LogSubscribers::ActionControllerSubscriber,
    active_job: Sentry::Rails::LogSubscribers::ActiveJobSubscriber,
    action_mailer: Sentry::Rails::LogSubscribers::ActionMailerSubscriber
  }
  # Patch Ruby logger to forward logs
  config.enabled_patches = image_build ? [] : [:logger]
end
