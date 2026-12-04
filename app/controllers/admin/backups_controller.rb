# frozen_string_literal: true

module Admin
  # Litestream replication of each database and the monthly restore check
  # (#243). The admin overview loads this page's status card into a
  # Turbo Frame, since reading the replicas asks S3.
  class BackupsController < ApplicationController
    before_action :ensure_admin
    skip_after_action :verify_authorized

    def show
      @backup_status = BackupStatus.new
      render partial: "status", locals: {status: @backup_status} if turbo_frame_request?
    end
  end
end
