# frozen_string_literal: true

module Admin
  # The admin home: what is waiting on a person first (AdminInbox), then every
  # admin page, grouped, with a line on what it is for, and whether backups
  # are working.
  class DashboardsController < ApplicationController
    before_action :ensure_admin
    skip_after_action :verify_authorized

    def show
      @inbox = AdminInbox.new
      @suggestion = @inbox.next_suggestion
      @sections = AdminNavigation.new.sections
      @backup_status = BackupStatus.new
    end
  end
end
