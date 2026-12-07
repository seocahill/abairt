# frozen_string_literal: true

# What the location write tools accept, and how their changes are recorded, so
# create_location and update_location can't drift apart.
module LocationFields
  PROPERTIES = {
    name: {type: "string", description: "The place's English (or usual) name"},
    irish_name: {type: ["string", "null"], description: "The place's Irish name"},
    location_type: {type: "string", enum: Location.location_types.keys},
    dialect_region: {type: "string", enum: Location.dialect_regions.keys},
    latitude: {type: ["number", "null"], minimum: -90, maximum: 90},
    longitude: {type: ["number", "null"], minimum: -180, maximum: 180},
    parent_id: {type: ["integer", "null"], description: "The id of the place this one is within"}
  }.freeze

  module_function

  def permit(attrs)
    attrs.transform_keys(&:to_sym).slice(*PROPERTIES.keys)
  end

  # Recorded against the admin, marked as made through the assistant, like its
  # edits to entries.
  def versioned_by(user, &)
    PaperTrail.request(whodunnit: user.id.to_s, controller_info: {via: Transcription::CorrectAsr::VIA}, &)
  end
end
