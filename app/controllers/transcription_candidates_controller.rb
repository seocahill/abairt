# frozen_string_literal: true

# Accepting or dismissing one line of a re-transcription (#133).
#
# PATCH with transcription_candidate[status] = accepted | dismissed, and for
# dismissed an optional review_note on why. Accepting
# goes through Transcription::AcceptCandidate, so a confirmed entry is never
# changed and every change is a normal versioned update.
class TranscriptionCandidatesController < ApplicationController
  include TranscriptionReview

  def update
    @candidate = TranscriptionCandidate.includes(transcription_run: :voice_recording).find(params[:id])
    authorize @candidate
    @run = @candidate.transcription_run
    @error = resolve
    @seen_at = seen_at
    @hide_cosmetic = params[:hide_cosmetic] == "1"

    respond_to do |format|
      format.turbo_stream { render status: (@error ? :unprocessable_content : :ok) }
      format.html { redirect_to transcription_run_path(@run, hide_cosmetic: params[:hide_cosmetic].presence), @error ? {alert: @error} : {} }
    end
  end

  private

  def resolve
    Transcription::ResolveCandidate.call(@candidate, by: current_user, status: candidate_params[:status],
      current_text: candidate_params[:current_text], note: candidate_params[:review_note])
  end

  def candidate_params
    params.require(:transcription_candidate).permit(:status, :current_text, :review_note)
  end
end
