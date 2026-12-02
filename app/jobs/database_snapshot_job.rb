# frozen_string_literal: true

# Every 6 hours (config/recurring.yml), one per database. A failed snapshot
# raises, so the failure reaches Sentry and Mission Control.
class DatabaseSnapshotJob < ApplicationJob
  queue_as :default

  def perform(database)
    DatabaseSnapshot.new(database).call
  end
end
