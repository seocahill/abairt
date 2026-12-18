# frozen_string_literal: true

# One place in full: its parent and the places within it, and the recordings
# and named speakers tied to it.
class GetLocationTool < ApplicationTool
  tool_name "get_location"
  title "Get a location"
  description "Fetch a location by id with its parent, the places within it, how many recordings " \
              "are linked to it and the named speakers heard in them."
  input_schema(
    properties: {
      id: {type: "integer", description: "The location id"}
    },
    required: ["id"]
  )
  annotations(**READS)

  def self.call(id:, server_context:)
    guard do
      location = Location.includes(:parent, :children).find(id)

      ok(Mcp::LocationSerializer.new(location).serializable_hash.merge(
        "parent" => location.parent && Mcp::LocationSerializer.new(location.parent).serializable_hash,
        "children" => Mcp::LocationSerializer.new(location.children.sort_by(&:name)).serializable_hash,
        "recordings_count" => location.all_voice_recordings.count,
        "speakers" => location.speakers.map { |speaker| {"id" => speaker.id, "name" => speaker.name} }
      ))
    end
  end
end
