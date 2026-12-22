class ApplicationJob < ActiveJob::Base
  # Network-level failures and rate limits that are worth another go (#293).
  # Solid Queue fails a job after one run unless it declares retry_on, so a
  # dropped connection to abair.ie, OpenAI or pyannote would otherwise wait
  # for FotheidilFixerJob (every 6 hours). Jobs that need a different policy
  # refer to this list, e.g. `retry_on(*TRANSIENT_ERRORS, attempts: 1)`.
  TRANSIENT_ERRORS = [
    Net::OpenTimeout,
    Net::ReadTimeout,
    Errno::ECONNRESET,
    Errno::ECONNREFUSED,
    Errno::EHOSTUNREACH,
    SocketError,
    OpenSSL::SSL::SSLError,
    Faraday::TimeoutError,
    Faraday::ConnectionFailed,
    Fotheidil::ApiService::TransientError,
    Asr::AbairClient::RateLimited
  ].freeze

  # About 3s, 18s, 83s and 258s apart, with jitter, then the job fails. A
  # retried job queues for its limits_concurrency slot like any other.
  RETRY_ATTEMPTS = 5

  retry_on(*TRANSIENT_ERRORS, wait: :polynomially_longer, attempts: RETRY_ATTEMPTS)

  # The record it was given has gone; there is nothing left to do.
  discard_on ActiveJob::DeserializationError
end
