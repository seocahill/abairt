# frozen_string_literal: true

module Admin
  # Every re-transcription (#133) across all recordings, newest first, so an
  # admin can see what is running, what failed and what is waiting for review.
  # Each run's own review page is TranscriptionRunsController#show.
  class TranscriptionRunsController < ApplicationController
    include Pagy::Method

    before_action :ensure_admin
    skip_after_action :verify_authorized

    def index
      scope = TranscriptionRun.includes(:voice_recording, :requested_by).newest_first
      scope = scope.where(status: params[:status]) if TranscriptionRun.statuses.key?(params[:status])

      @pagy, @runs = pagy(scope, limit: 25)
      @stats = TranscriptionRun.group(:status).count.symbolize_keys
      @waiting = TranscriptionCandidate.pending.where(transcription_run_id: @runs.map(&:id)).group(:transcription_run_id).count
    end
  end
end
