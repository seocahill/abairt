# frozen_string_literal: true

# Decides what share of requests and jobs Sentry traces (#231).
#
# Sentry's span quota ran out for three weeks in November 2026 because every
# request and job was traced. Errors are a separate quota and are always sent;
# this only decides how much performance data is kept.
#
#   SentryTraceSampler.call(transaction_context: { name: "/up", op: "http.server" })
#   # => 0
class SentryTraceSampler
  # Change the rates here. A request's name is its path; a job's is its class.
  RATES = {
    # Health checks and the PWA files: noise, never traced.
    "/up" => 0,
    "/manifest" => 0,
    "/service-worker" => 0,
    # Runs every minute and nearly always finds nothing to do.
    "ProcessVoiceRecordingEntryJob" => 0.01,
    # Rare and slow: always worth a full trace.
    "TranscriptionRerunJob" => 1.0,
    "ProcessFotheidilVideoJob" => 1.0,
    "FotheidilFixerJob" => 1.0,
    "DatabaseSnapshotJob" => 1.0,
    "DatabaseRestoreCheckJob" => 1.0,
    # Queued once per segment by a Fotheidil import, so it must not inherit
    # the import's 1.0.
    "ProcessDiarizationSegmentJob" => 0.05
  }.freeze

  DEFAULT_RATE = 0.05

  def self.call(sampling_context)
    new(sampling_context).rate
  end

  def initialize(sampling_context)
    @name = sampling_context.dig(:transaction_context, :name).to_s
    @op = sampling_context.dig(:transaction_context, :op).to_s
    @parent_sampled = sampling_context[:parent_sampled]
  end

  # A named rate wins, so a rare job is traced even when the request that
  # queued it was not.
  def rate
    RATES.fetch(name_without_format) { inherited_rate }
  end

  private

  # A job follows whoever queued it, so a trace is kept or dropped whole.
  # A request doesn't: any client could force tracing with a sentry-trace
  # header, and there is no browser SDK sending real ones.
  def inherited_rate
    return DEFAULT_RATE if @parent_sampled.nil? || !@op.start_with?("queue.")

    @parent_sampled
  end

  # "/manifest.json" and "/service-worker.js" are the same routes as above.
  def name_without_format
    @name.sub(/\.\w+\z/, "")
  end
end
