# frozen_string_literal: true

# Monthly (config/recurring.yml). A failed check is recorded for the admin
# dashboard and raised so it reaches Sentry.
class DatabaseRestoreCheckJob < ApplicationJob
  queue_as :default

  def perform
    check = DatabaseRestoreCheck.new.call
    raise DatabaseRestoreCheck::Failed, check.details unless check.ok?
  end
end
