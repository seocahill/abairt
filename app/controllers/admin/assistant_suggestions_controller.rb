# frozen_string_literal: true

module Admin
  # Using or rejecting one of the assistant's waiting suggestions from the
  # assistant edits page, the same way as on its recording's review page. A
  # rejection can carry a note on why, which the assistant reads back through
  # list_rejected_suggestions.
  class AssistantSuggestionsController < ApplicationController
    before_action :ensure_admin
    skip_after_action :verify_authorized

    def update
      candidate = TranscriptionCandidate.differs.where(transcription_run: TranscriptionRun.assistant).find(params[:id])
      @error = Transcription::ResolveCandidate.call(candidate, by: current_user, status: suggestion_params[:status],
        current_text: suggestion_params[:current_text], note: suggestion_params[:review_note])
      @row = AssistantEdits.waiting_rows(TranscriptionCandidate.where(id: candidate.id)).first

      respond_to do |format|
        format.turbo_stream { render status: (@error ? :unprocessable_content : :ok) }
        format.html { redirect_back_or_to admin_assistant_edits_path(kind: "waiting"), @error ? {alert: @error} : {} }
      end
    end

    private

    def suggestion_params
      params.require(:transcription_candidate).permit(:status, :current_text, :review_note)
    end
  end
end
