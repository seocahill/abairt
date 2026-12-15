# frozen_string_literal: true

# Base class for every abairt MCP tool.
#
# Tools are thin adapters: they parse validated input, resolve the acting admin user from the
# server context, delegate to the same models/services/operations the rest of the app uses,
# authorize writes with Pundit, and serialize the result with the shared MCP serializers.
#
# Subclasses register themselves in REGISTRY (see `inherited`) so McpController can expose the
# full set without an eager-loading dependency. Each concrete tool must live in app/mcp and
# subclass ApplicationTool.
class ApplicationTool < MCP::Tool
  # Explicit registry, ordered as declared. Populated by `inherited` when each tool file loads.
  REGISTRY = []

  # How an MCP write is marked in PaperTrail's `via`. Changes to the Irish keep
  # Transcription::CorrectAsr::VIA ("mcp"), which the admin Assistant edits page lists; every
  # other write the assistant makes is "mcp_tool", so that page isn't filled with rows whose
  # Irish didn't change.
  VIA_TOOL = "mcp_tool"

  # Tool annotations (MCP spec, "Tool annotations"): hints that tell a client which tools only
  # read, so it can skip confirming them. They are advisory; Pundit stays the real gate. Writes
  # are not destructive because every edit is versioned and reversible. Every tool works on
  # abairt's own corpus (a closed world) unless it says otherwise.
  READS = {read_only_hint: true, destructive_hint: false, idempotent_hint: true, open_world_hint: false}.freeze
  WRITES = {read_only_hint: false, destructive_hint: false, open_world_hint: false}.freeze

  class << self
    def inherited(subclass)
      super
      REGISTRY << subclass unless REGISTRY.include?(subclass)
    end

    # Every registered tool. Eager-loads app/mcp first so REGISTRY is complete even under lazy
    # autoloading in development (in eager-loaded environments this is a no-op).
    def all
      loader = Rails.autoloaders.main
      loader.eager_load_dir(Rails.root.join("app/mcp")) if loader.respond_to?(:eager_load_dir)
      REGISTRY
    end

    # The admin User acting through the MCP session.
    def current_user(server_context)
      server_context.fetch(:user)
    end

    def host(server_context)
      server_context[:host]
    end

    # Runs a write as the admin, marked as made through the assistant, so the history names the
    # person and not "system" (McpController is an API controller, so PaperTrail's whodunnit
    # isn't set for it). PaperTrail restores the previous request state when the block ends or
    # raises, so nothing leaks into the next call.
    #
    #   ApplicationTool.as_assistant(admin) { entry.update!(translation: "…") }
    def as_assistant(user, via: VIA_TOOL, &)
      PaperTrail.request(whodunnit: user.id.to_s, controller_info: {via:}, &)
    end

    # Pundit authorization for write tools. Raises Pundit::NotAuthorizedError on failure, which
    # `call` implementations rescue via `guard` to return a clean tool error.
    def authorize!(user, record, action)
      policy = Pundit.policy!(user, record)
      raise Pundit::NotAuthorizedError.new(query: action, record: record, policy: policy) unless policy.public_send(action)

      record
    end

    # Wraps a tool body, translating the common domain failures into structured tool errors
    # instead of 500s so the model gets an actionable message.
    def guard
      yield
    rescue ActiveRecord::RecordNotFound => e
      error(e.message.presence || "Record not found.")
    rescue Pundit::NotAuthorizedError
      error("You are not authorized to perform that action.")
    rescue ActiveRecord::RecordInvalid => e
      error("Validation failed: #{e.record.errors.full_messages.join("; ")}")
    end

    # Success response. Serializes to pretty JSON text and mirrors it as structuredContent so
    # both text-only and structured MCP clients get the data.
    def ok(data)
      MCP::Tool::Response.new(
        [{type: "text", text: JSON.pretty_generate(data)}],
        structured_content: data
      )
    end

    # Error response flagged with isError so the client/model can react.
    def error(message)
      MCP::Tool::Response.new([{type: "text", text: message}], error: true)
    end
  end
end
