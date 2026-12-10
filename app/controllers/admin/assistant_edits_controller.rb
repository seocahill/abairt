# frozen_string_literal: true

module Admin
  # The admin MCP assistant's changes to entries' Irish, to check in batches:
  # by recording, day and kind (applied by it, or its suggestions a person
  # used), and its suggestions still waiting for review. Read-only; undoing one
  # goes through the existing version restore, and a waiting suggestion is
  # used on its recording's review page.
  class AssistantEditsController < ApplicationController
    before_action :ensure_admin
    skip_after_action :verify_authorized

    def index
      @on = parse_date(params[:on])
      @kind = kind
      edits = AssistantEdits.new(recording_id: params[:recording], on: @on, kind: (@kind unless waiting?))
      if waiting?
        @pagy, candidates = pagy(edits.waiting, limit: 50)
        @waiting = AssistantEdits.waiting_rows(candidates)
      else
        @pagy, versions = pagy(edits.versions, limit: 50)
        @rows = AssistantEdits.rows(versions)
      end
      @recordings = AssistantEdits.recordings
    end

    private

    def kind
      params[:kind] if AssistantEdits::KINDS.key?(params[:kind]) || params[:kind] == "waiting"
    end

    def waiting?
      @kind == "waiting"
    end

    def parse_date(value)
      Date.iso8601(value) if value.present?
    rescue Date::Error
      nil
    end
  end
end
