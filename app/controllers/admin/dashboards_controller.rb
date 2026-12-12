# frozen_string_literal: true

module Admin
  # The admin home, an inbox worked one item at a time: the next assistant
  # suggestion to use or keep (Skip moves past it with ?after=), then
  # re-transcriptions ready for review and sign-ups to let in. Beside it,
  # where the checking stands (RecordingProgress) and whether backups work.
  class DashboardsController < ApplicationController
    before_action :ensure_admin
    skip_after_action :verify_authorized

    def show
      @inbox = AdminInbox.new
      @suggestion = @inbox.next_suggestion(after: params[:after])
      @runs = TranscriptionRun.awaiting_review.includes(:voice_recording).newest_first.limit(3)
      @signups = User.active.of_kind(:members).pending.order(:created_at).limit(5)
      @to_check = RecordingProgress.recordings("needs_checking").limit(5)
      @progress = RecordingProgress.new(@to_check)
      @overall = RecordingProgress.overall
      @check_mode = Flipper.enabled?(:f140_check_mode, current_user)
      @backup_status = BackupStatus.new
    end
  end
end
