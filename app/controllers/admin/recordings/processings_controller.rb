# frozen_string_literal: true

module Admin
  module Recordings
    # "Try again now" on the Processing filter (#295): queues the same job
    # FotheidilFixerJob does, with the abair.ie job id the recording already
    # has, so a transcript abair.ie is making is fetched, never resubmitted.
    # Only for listed recordings that failed or are waiting to start, with no
    # job already queued: one transcribing or making lines has its checks
    # running, and a completed one would be transcribed again.
    class ProcessingsController < ApplicationController
      before_action :ensure_admin
      skip_after_action :verify_authorized

      def create
        recording = VoiceRecording.find(params[:recording_id])
        return redirect_back_to_filter(alert: "#{title(recording)} has no media to send to abair.ie.") unless recording.media.attached?
        return redirect_back_to_filter(alert: "#{title(recording)} isn't waiting or failed, so there is nothing to try again.") unless RecordingPipeline.recordings.exists?(recording.id)
        return redirect_back_to_filter(alert: "#{title(recording)} is already on its way.") unless RecordingPipeline.new([recording]).for(recording).retryable?

        ProcessFotheidilVideoJob.perform_later(recording.id, recording.fotheidil_video_id)
        redirect_back_to_filter(notice: "Queued: #{title(recording)}")
      end

      private

      def title(recording) = recording.title.presence || "Recording #{recording.id}"

      def redirect_back_to_filter(**flash)
        redirect_to admin_recordings_path(show: Admin::RecordingsController::PROCESSING, q: params[:q].presence), **flash
      end
    end
  end
end
