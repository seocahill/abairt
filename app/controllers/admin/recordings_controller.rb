# frozen_string_literal: true

module Admin
  # Every recording and where its transcription stands, the most unchecked
  # lines first: the admin's overview of the work, and the way into check
  # mode, the recording itself or its re-transcription. Filtered by what
  # needs doing (RecordingProgress::FILTERS) and searchable by title.
  #
  # The Processing filter instead lists the recordings still on their way
  # through abair.ie, with their stage, error and abair.ie's quota
  # (RecordingPipeline, #295).
  class RecordingsController < ApplicationController
    include Pagy::Method

    PROCESSING = "processing"
    FILTERS = [*RecordingProgress::FILTERS, PROCESSING].freeze

    before_action :ensure_admin
    skip_after_action :verify_authorized

    def index
      @filter = params[:show].presence_in(FILTERS) || "needs_checking"
      @failed_count = RecordingPipeline.failed.count
      @overall = RecordingProgress.overall
      (@filter == PROCESSING) ? processing : progress
    end

    private

    def progress
      @pagy, @recordings = pagy(RecordingProgress.recordings(@filter, search: params[:q]).includes(:speakers), limit: 30)
      @progress = RecordingProgress.new(@recordings)
      @check_mode = Flipper.enabled?(:f140_check_mode, current_user)
    end

    def processing
      @pagy, @recordings = pagy(RecordingPipeline.recordings(search: params[:q]).includes(:media_attachment), limit: 30)
      @pipeline = RecordingPipeline.new(@recordings)
      @abair_key = RecordingPipeline.abair_key
      @next_automatic_try = RecordingPipeline.next_automatic_try if @failed_count.positive?
    end
  end
end
