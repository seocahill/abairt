# frozen_string_literal: true

# A place for the assistant: its names, where it is, and which dialect region
# and place above it it belongs to.
class Mcp::LocationSerializer
  include Alba::Resource

  attributes :id, :name, :irish_name, :location_type, :dialect_region, :parent_id

  attribute :latitude do |location|
    location.latitude&.to_f
  end

  attribute :longitude do |location|
    location.longitude&.to_f
  end
end
