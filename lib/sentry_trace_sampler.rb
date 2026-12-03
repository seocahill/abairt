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
    "DatabaseRestoreCheckJob" => 1.0
  }.freeze

  DEFAULT_RATE = 0.05

  def self.call(sampling_context)
    new(sampling_context).rate
  end

  def initialize(sampling_context)
    @name = sampling_context.dig(:transaction_context, :name).to_s
    @parent_sampled = sampling_context[:parent_sampled]
  end

  # A named rate wins, so a rare job is traced even when the request that
  # queued it was not. Otherwise follow the caller's decision, so a trace is
  # kept or dropped whole.
  def rate
    RATES.fetch(name_without_format) do
      @parent_sampled.nil? ? DEFAULT_RATE : @parent_sampled
    end
  end

  private

  # "/manifest.json" and "/service-worker.js" are the same routes as above.
  def name_without_format
    @name.sub(/\.\w+\z/, "")
  end
end
