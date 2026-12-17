# frozen_string_literal: true

module Api
  # The public API's OpenAPI description, from config/openapi.yaml, with the
  # server filled in from the request so it points at whichever host asked.
  class OpenapiController < ActionController::API
    DOCUMENT = Rails.root.join("config/openapi.yaml")

    def show
      render json: document.merge("servers" => [{"url" => request.base_url, "description" => "Current server"}])
    end

    private

    def document = YAML.load_file(DOCUMENT)
  end
end
