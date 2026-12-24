# frozen_string_literal: true

module TranscriptionCandidates
  # "Undo" on a retime a person used: the line gets back the times and the
  # clip it had, together (Transcription::RevertRetime). Whoever may review
  # the run may undo it.
  class ReversionsController < ApplicationController
    include TranscriptionReview

    def create
      candidate = TranscriptionCandidate.includes(:transcription_run, :dictionary_entry).find(params[:transcription_candidate_id])
      authorize candidate, :update?

      service = Transcription::RevertRetime.new(candidate, by: current_user)
      flash_message = service.call ? {notice: "The line's earlier times and clip are back."} : {alert: service.error}
      redirect_to transcription_run_path(candidate.transcription_run, anchor: helpers.dom_id(candidate)), flash_message
    end
  end
end
