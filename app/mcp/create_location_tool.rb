# frozen_string_literal: true

# Add a place. Check list_locations first: a place may already be there under
# its English or Irish name.
class CreateLocationTool < ApplicationTool
  tool_name "create_location"
  description "Create a location. Check list_locations first so the place isn't added twice " \
              "(it may exist under its English or Irish name). Changes are versioned."
  input_schema(
    properties: LocationFields::PROPERTIES,
    required: ["name", "dialect_region"]
  )

  def self.call(server_context:, **attrs)
    guard do
      user = current_user(server_context)
      location = Location.new(LocationFields.permit(attrs))
      authorize!(user, location, :create?)

      LocationFields.versioned_by(user) { location.save! }
      ok(Mcp::LocationSerializer.new(location).serializable_hash)
    end
  end
end
