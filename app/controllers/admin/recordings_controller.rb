# frozen_string_literal: true

module Admin
  # Every recording and where its transcription stands, the most unchecked
  # lines first: the admin's overview of the work, and the way into check
  # mode, the recording itself or its re-transcription. Filtered by what
  # needs doing (RecordingProgress::FILTERS) and searchable by title.
  class RecordingsController < ApplicationController
    include Pagy::Method

    before_action :ensure_admin
    skip_after_action :verify_authorized

    def index
      @filter = params[:show].presence_in(RecordingProgress::FILTERS) || "needs_checking"
      @pagy, @recordings = pagy(RecordingProgress.recordings(@filter, search: params[:q]).includes(:speakers), limit: 30)
      @progress = RecordingProgress.new(@recordings)
      @overall = RecordingProgress.overall
      @check_mode = Flipper.enabled?(:f140_check_mode, current_user)
    end
  end
end
