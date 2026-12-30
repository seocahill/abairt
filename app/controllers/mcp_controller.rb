# frozen_string_literal: true

# Model Context Protocol (MCP) endpoint exposed over the Streamable HTTP transport so that
# Claude web (and other MCP clients) can call the abairt tools.
#
# Requests are authorized with a Doorkeeper OAuth access token. When the token is missing or
# invalid we return a 401 with a `WWW-Authenticate` header pointing at the protected resource
# metadata, which is how MCP clients discover the authorization server (RFC 9728).
class McpController < ActionController::API
  MCP_SCOPE = :mcp

  before_action :authenticate_mcp!

  # Handles POST (JSON-RPC), GET (SSE) and DELETE (session end) per the transport spec.
  def handle
    server = MCP::Server.new(
      name: "abairt",
      title: "Abairt Irish Dictionary",
      version: "1.0.0",
      instructions: "Research and edit the abairt Irish-language corpus as a translation " \
                    "assistant: search and read dictionary entries (including unconfirmed " \
                    "drafts), recordings and their segments, speaker/dialect context and " \
                    "translation history, save translations, tags and confirmations, add notes to " \
                    "entries (kept alongside earlier notes, never replacing them), and " \
                    "correct Irish transcriptions (saved directly on untouched machine ASR, " \
                    "otherwise queued for a person to review), propose new times for lines " \
                    "whose subtitles are in the wrong place and propose superseding lines that " \
                    "repeat another line of their recording (both always queued for a person to " \
                    "review), list suggestions waiting for a decision and accept one when the " \
                    "person you work with says so, and read and correct the " \
                    "locations speakers and recordings come from. Short clips of a recording " \
                    "can be re-run through abair.ie's current recogniser to compare, read-only. " \
                    "All edits are versioned and reversible.",
      tools: ApplicationTool.all,
      server_context: {
        user: current_user,
        host: request.base_url
      }
    )

    transport = MCP::Server::Transports::StreamableHTTPTransport.new(
      server,
      stateless: true,
      # This controller buffers the whole response, so it cannot hold a `subscriptions/listen`
      # SSE stream open; the transport answers that method as unimplemented instead.
      serve_subscriptions_listen: false,
      allowed_hosts: Rails.configuration.x.mcp.allowed_hosts
    )

    # Rails may have already consumed the body while parsing params; rewind so the transport
    # can read the raw JSON-RPC payload.
    request.body.rewind if request.body.respond_to?(:rewind)

    status, headers, body = transport.handle_request(request)
    send_transport_response(status, headers, body)
  end

  private

  attr_reader :current_user

  def authenticate_mcp!
    access_token = Doorkeeper::OAuth::Token.authenticate(
      request, *Doorkeeper.config.access_token_methods
    )

    if access_token&.acceptable?([MCP_SCOPE])
      user = User.find_by(id: access_token.resource_owner_id, confirmed: true)
      # The assistant sees and edits the whole corpus, so it is restricted to admins.
      # Per-record authorization for writes is still enforced by Pundit inside each tool.
      @current_user = user if user&.admin?
    end

    render_unauthorized unless @current_user
  end

  def render_unauthorized
    metadata_url = "#{request.base_url}/.well-known/oauth-protected-resource"
    response.headers["WWW-Authenticate"] = %(Bearer resource_metadata="#{metadata_url}")
    render(
      json: {jsonrpc: "2.0", id: nil, error: {code: -32_001, message: "Unauthorized"}},
      status: :unauthorized
    )
  end

  def send_transport_response(status, headers, body)
    payload = +""
    body.each { |part| payload << part.to_s }
    body.close if body.respond_to?(:close)

    headers.each do |name, value|
      next if name.to_s.downcase == "content-length"

      response.headers[name] = value
    end

    render(
      body: payload,
      status: status,
      content_type: headers["Content-Type"] || "application/json"
    )
  end
end
