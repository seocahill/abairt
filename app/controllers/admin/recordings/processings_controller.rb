# frozen_string_literal: true

module Admin
  module Recordings
    # "Try again now" on the Processing filter (#295): queues the same job
    # FotheidilFixerJob does, with the abair.ie job id the recording already
    # has, so a transcript abair.ie is making is fetched, never resubmitted.
    # Only for failed recordings and ones waiting to start: one already
    # transcribing or making lines has its checks running.
    class ProcessingsController < ApplicationController
      before_action :ensure_admin
      skip_after_action :verify_authorized

      def create
        recording = VoiceRecording.find(params[:recording_id])
        return redirect_back_to_filter(alert: "#{title(recording)} has no media to send to abair.ie.") unless recording.media.attached?
        return redirect_back_to_filter(alert: "#{title(recording)} is already on its way.") unless RecordingPipeline.new.for(recording).retryable?

        ProcessFotheidilVideoJob.perform_later(recording.id, recording.fotheidil_video_id)
        redirect_back_to_filter(notice: "Queued: #{title(recording)}")
      end

      private

      def title(recording) = recording.title.presence || "Recording #{recording.id}"

      def redirect_back_to_filter(**flash)
        redirect_to admin_recordings_path(show: Admin::RecordingsController::PROCESSING), **flash
      end
    end
  end
end
