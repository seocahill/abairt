require "test_helper"

class LocationToolsTest < ActiveSupport::TestCase
  setup do
    @admin = users(:admin)
    @context = {user: @admin, host: "example.com"}
    @belmullet = locations(:belmullet)
    @achill = locations(:achill)
  end

  test "list_locations filters by name and dialect region and counts recordings" do
    VoiceRecordingLocation.create!(location: @belmullet, voice_recording: voice_recordings(:two))

    response = ListLocationsTool.call(query: "mullet", dialect_region: "erris", server_context: @context)

    assert_not response.error?
    assert_equal [@belmullet.id], response.structured_content[:locations].pluck("id")
    assert_equal 1, response.structured_content[:locations].first["recordings_count"]
  end

  test "get_location includes its parent and the places within it" do
    county = Location.create!(name: "Mayo", dialect_region: :other, location_type: :county)
    @belmullet.update!(parent: county)

    response = GetLocationTool.call(id: county.id, server_context: @context)

    assert_not response.error?
    assert_equal [@belmullet.id], response.structured_content["children"].pluck("id")
  end

  test "create_location saves a place, versioned as the admin through the assistant" do
    response = CreateLocationTool.call(name: "Doohoma", irish_name: "Dumha Thuama", dialect_region: "erris",
      latitude: 54.06, longitude: -9.93, server_context: @context)

    assert_not response.error?
    location = Location.find(response.structured_content["id"])
    assert_equal "Dumha Thuama", location.irish_name
    version = location.versions.sole
    assert_equal [@admin.id.to_s, "mcp"], [version.whodunnit, version.via]
  end

  test "an unknown dialect region is a tool error, not a crash" do
    response = CreateLocationTool.call(name: "Somewhere", dialect_region: "munster", server_context: @context)

    assert response.error?
    assert_match "Dialect region", response.content.first[:text]
  end

  test "update_location changes only the fields given and clears a field given as null" do
    @belmullet.update!(irish_name: "Béal an Mhuirthead", latitude: 54.2)

    response = UpdateLocationTool.call(id: @belmullet.id, irish_name: nil, longitude: -9.99, server_context: @context)

    assert_not response.error?
    @belmullet.reload
    assert_nil @belmullet.irish_name
    assert_equal [54.2, -9.99], [@belmullet.latitude.to_f, @belmullet.longitude.to_f]
    assert_equal "Belmullet", @belmullet.name
  end

  test "update_location refuses a parent that is the place itself or doesn't exist" do
    assert UpdateLocationTool.call(id: @belmullet.id, parent_id: @belmullet.id, server_context: @context).error?
    assert UpdateLocationTool.call(id: @belmullet.id, parent_id: 0, server_context: @context).error?
    assert_nil @belmullet.reload.parent_id
  end

  test "update_location with nothing to change is an error" do
    assert UpdateLocationTool.call(id: @belmullet.id, server_context: @context).error?
  end

  test "only an admin can change a location" do
    response = UpdateLocationTool.call(id: @achill.id, name: "Changed", server_context: {user: users(:two)})

    assert response.error?
    assert_equal "Achill", @achill.reload.name
  end
end
