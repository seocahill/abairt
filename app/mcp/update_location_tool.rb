# frozen_string_literal: true

# Correct a place: only the fields given change, and a field given as null is
# cleared.
class UpdateLocationTool < ApplicationTool
  tool_name "update_location"
  title "Update a location"
  description "Update a location. Only the fields you pass change; pass null to clear an optional " \
              "field (irish_name, latitude, longitude, parent_id). Changes are versioned and reversible."
  input_schema(
    properties: {id: {type: "integer", description: "The location id"}}.merge(LocationFields::PROPERTIES),
    required: ["id"]
  )
  annotations(**WRITES, idempotent_hint: true)

  def self.call(id:, server_context:, **attrs)
    guard do
      user = current_user(server_context)
      location = Location.find(id)
      authorize!(user, location, :update?)

      changes = LocationFields.permit(attrs)
      return error("Provide at least one field to change.") if changes.empty?

      location.assign_attributes(changes)
      as_assistant(user, via: LocationFields::VIA) { location.save! }
      ok(Mcp::LocationSerializer.new(location).serializable_hash)
    end
  end
end
