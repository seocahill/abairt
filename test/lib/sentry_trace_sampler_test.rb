require "test_helper"

class SentryTraceSamplerTest < ActiveSupport::TestCase
  test "never traces the health check or the PWA files" do
    assert_equal 0, rate("/up")
    assert_equal 0, rate("/manifest.json")
    assert_equal 0, rate("/service-worker.js")
  end

  test "traces 1% of the every-minute recording job" do
    assert_equal 0.01, rate("ProcessVoiceRecordingEntryJob", op: "queue.process")
  end

  test "traces every rare, slow job" do
    %w[TranscriptionRerunJob ProcessFotheidilVideoJob FotheidilFixerJob DatabaseSnapshotJob DatabaseRestoreCheckJob].each do |job|
      assert_equal 1.0, rate(job, op: "queue.process"), job
    end
  end

  # At sampling time a request is named by its path; Controller#action is
  # only set later, so DictionaryEntriesController#show is "/dictionary_entries/:id".
  test "traces 5% of everything else, such as a dictionary entry page" do
    assert_equal 0.05, rate("/dictionary_entries/123")
    assert_equal 0.05, rate("/voice_recordings")
  end

  test "a job follows the decision of whoever queued it" do
    assert_equal true, rate("EmbedDictionaryEntryJob", op: "queue.process", parent_sampled: true)
    assert_equal false, rate("EmbedDictionaryEntryJob", op: "queue.process", parent_sampled: false)
  end

  test "a request ignores an incoming sentry-trace decision" do
    assert_equal 0.05, rate("/dictionary_entries/123", parent_sampled: true)
  end

  test "segment jobs queued by a fully traced import are sampled on their own" do
    assert_equal 0.05, rate("ProcessDiarizationSegmentJob", op: "queue.process", parent_sampled: true)
  end

  test "a named rate wins over the caller's decision" do
    assert_equal 1.0, rate("TranscriptionRerunJob", op: "queue.process", parent_sampled: false)
    assert_equal 0, rate("/up", parent_sampled: true)
  end

  test "is the sampler Sentry is configured with" do
    context = {transaction_context: {name: "/up", op: "http.server"}, parent_sampled: nil}

    assert_equal 0, Sentry.configuration.traces_sampler.call(context)
    assert_nil Sentry.configuration.traces_sample_rate
  end

  private

  def rate(name, op: "http.server", parent_sampled: nil)
    SentryTraceSampler.call(transaction_context: {name: name, op: op}, parent_sampled: parent_sampled)
  end
end
