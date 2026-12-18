# frozen_string_literal: true

# Add a place. Check list_locations first: a place may already be there under
# its English or Irish name.
class CreateLocationTool < ApplicationTool
  tool_name "create_location"
  title "Create a location"
  description "Create a location. Check list_locations first so the place isn't added twice " \
              "(it may exist under its English or Irish name). Changes are versioned."
  input_schema(
    properties: LocationFields::PROPERTIES,
    required: ["name", "dialect_region"]
  )
  annotations(**WRITES, idempotent_hint: false)

  def self.call(server_context:, **attrs)
    guard do
      user = current_user(server_context)
      location = Location.new(LocationFields.permit(attrs))
      authorize!(user, location, :create?)

      as_assistant(user, via: LocationFields::VIA) { location.save! }
      ok(Mcp::LocationSerializer.new(location).serializable_hash)
    end
  end
end
