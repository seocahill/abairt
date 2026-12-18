# frozen_string_literal: true

# The places speakers and recordings are tied to, for finding one to read or
# fix, or checking a place doesn't exist before creating it.
class ListLocationsTool < ApplicationTool
  tool_name "list_locations"
  title "List locations"
  description "List locations (places speakers and recordings come from), by dialect region then " \
              "name, with how many recordings each is linked to. Filter by a name or Irish name " \
              "substring, dialect region or location type."
  input_schema(
    properties: {
      query: {type: "string", description: "Optional substring of the name or Irish name"},
      dialect_region: {type: "string", enum: Location.dialect_regions.keys},
      location_type: {type: "string", enum: Location.location_types.keys},
      limit: {type: "integer", description: "Max results (default 50, max 200)"}
    },
    required: []
  )
  annotations(**READS)

  def self.call(server_context:, query: nil, dialect_region: nil, location_type: nil, limit: 50)
    guard do
      locations = Location.order(:dialect_region, :name).limit(limit.to_i.clamp(1, 200))
      locations = locations.where("name LIKE :q OR irish_name LIKE :q", q: "%#{Location.sanitize_sql_like(query)}%") if query.present?
      locations = locations.where(dialect_region:) if dialect_region.present?
      locations = locations.where(location_type:) if location_type.present?
      locations = locations.to_a

      counts = VoiceRecordingLocation.where(location_id: locations.map(&:id)).group(:location_id).count
      ok(count: locations.size, locations: locations.map { |location|
        Mcp::LocationSerializer.new(location).serializable_hash.merge("recordings_count" => counts.fetch(location.id, 0))
      })
    end
  end
end
