# frozen_string_literal: true

module Api
  class BaseController < ActionController::API
    include ActionController::HttpAuthentication::Token::ControllerMethods
    include Rails.application.routes.url_helpers

    # What the terms (DATA_AND_API_TERMS.md §5) ask apps to show beside Abairt
    # recordings and transcripts. Sent with every successful response.
    ATTRIBUTION = {
      text: "Recordings and transcripts from Abairt (abairt.com)",
      url: "https://abairt.com",
      terms_url: "https://github.com/seocahill/abairt/blob/master/DATA_AND_API_TERMS.md"
    }.freeze

    before_action :authenticate_api_token!

    private

    def authenticate_api_token!
      authenticate_or_request_with_http_token do |token, _options|
        @current_api_user = User.find_by(api_token: token)
        Current.user = @current_api_user if @current_api_user
        @current_api_user.present?
      end
    end

    def render_with_attribution(body, status: :ok)
      render json: body.merge(attribution: ATTRIBUTION), status:
    end

    # For serializers that link back to pages on the site that answered.
    def link_params = {url_options: {protocol: request.protocol, host: request.host, port: request.optional_port}}

    attr_reader :current_api_user
  end
end
