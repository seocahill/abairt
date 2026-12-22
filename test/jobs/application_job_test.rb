# frozen_string_literal: true

require "test_helper"

class ApplicationJobTest < ActiveJob::TestCase
  class FlakyJob < ApplicationJob
    cattr_accessor :runs, default: 0

    def perform(error_class)
      self.class.runs += 1
      raise error_class.constantize, "boom"
    end
  end

  class RecordJob < ApplicationJob
    cattr_accessor :ran, default: false

    def perform(_entry)
      self.class.ran = true
    end
  end

  setup do
    FlakyJob.runs = 0
    RecordJob.ran = false
  end

  test "a network error is retried with a wait" do
    assert_enqueued_with(job: FlakyJob, args: ["Net::ReadTimeout"]) do
      FlakyJob.perform_now("Net::ReadTimeout")
    end

    retry_at = enqueued_jobs.last[:at]
    assert retry_at, "the retry should be scheduled, not immediate"
    assert_operator retry_at, :>, Time.current.to_f
  end

  test "a network error is tried five times in all, then fails" do
    FlakyJob.perform_later("Net::ReadTimeout")
    4.times { perform_enqueued_jobs(only: FlakyJob) }
    assert_equal 4, FlakyJob.runs
    assert_enqueued_jobs 1, only: FlakyJob

    assert_raises(Net::ReadTimeout) { perform_enqueued_jobs(only: FlakyJob) }
    assert_equal 5, FlakyJob.runs
    assert_no_enqueued_jobs(only: FlakyJob)
  end

  test "every transient error is retried" do
    ApplicationJob::TRANSIENT_ERRORS.each do |error_class|
      assert_enqueued_with(job: FlakyJob, args: [error_class.name]) do
        FlakyJob.perform_now(error_class.name)
      end
    end
  end

  test "any other error fails at once" do
    assert_no_enqueued_jobs(only: FlakyJob) do
      assert_raises(ArgumentError) { FlakyJob.perform_now("ArgumentError") }
    end

    assert_equal 1, FlakyJob.runs
  end

  test "a job whose record was deleted before it ran is discarded" do
    entry = DictionaryEntry.create!(owner: users(:one), speaker: users(:one), word_or_phrase: "application-job-test")
    RecordJob.perform_later(entry)
    entry.destroy!

    assert_nothing_raised { perform_enqueued_jobs(only: RecordJob) }
    assert_not RecordJob.ran
    assert_no_enqueued_jobs(only: RecordJob)
  end

  test "a broadcast is not retried, so nobody gets it twice" do
    email = Email.create!(subject: "News", rich_content: "Hello", sent_by: users(:admin))
    UserMailer.stubs(:broadcast_email).raises(Net::ReadTimeout)

    assert_no_enqueued_jobs(only: BroadcastEmailJob) do
      assert_raises(Net::ReadTimeout) { BroadcastEmailJob.perform_now(email.id, users(:one).id) }
    end
  end
end
