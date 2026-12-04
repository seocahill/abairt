# frozen_string_literal: true

module Admin
  # The admin home: every admin page, grouped, with a line on what it is for,
  # and whether backups are working (loaded into a frame from Admin::BackupsController).
  class DashboardsController < ApplicationController
    before_action :ensure_admin
    skip_after_action :verify_authorized

    def show
      @sections = AdminNavigation.new.sections
    end
  end
end
