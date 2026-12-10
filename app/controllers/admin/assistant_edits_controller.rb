# frozen_string_literal: true

module Admin
  # The admin MCP assistant's changes to entries' Irish, to check in batches:
  # by recording, day and kind (applied by it, or its suggestions a person
  # used). Read-only; undoing one goes through the existing version restore.
  class AssistantEditsController < ApplicationController
    before_action :ensure_admin
    skip_after_action :verify_authorized

    def index
      @on = parse_date(params[:on])
      edits = AssistantEdits.new(recording_id: params[:recording], on: @on, kind: kind)
      @pagy, versions = pagy(edits.versions, limit: 50)
      @rows = AssistantEdits.rows(versions)
      @recordings = AssistantEdits.recordings
      @waiting = AssistantEdits.awaiting_review
      @kind = kind
    end

    private

    def kind
      params[:kind] if AssistantEdits::KINDS.key?(params[:kind])
    end

    def parse_date(value)
      Date.iso8601(value) if value.present?
    rescue Date::Error
      nil
    end
  end
end
