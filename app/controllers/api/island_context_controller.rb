# frozen_string_literal: true

module Api
  class IslandContextController < BaseController
    rate_limit to: 100, within: 1.hour, by: -> { current_api_user&.id || request.remote_ip }

    # POST /api/island_context
    # Params:
    #   description (required) - English description of the island scenario
    #   limit (optional)       - max results to return, default 20, max 50
    def create
      description = params[:description].to_s.strip

      if description.blank?
        return render json: { error: "description is required" }, status: :unprocessable_entity
      end

      entries = IslandContextService.new(description, limit: params[:limit]).call

      render_with_attribution({
        entries: Api::TranscriptionSerializer.new(entries, params: link_params).serializable_hash,
        meta: { count: entries.size }
      })
    end
  end
end
