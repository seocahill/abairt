# frozen_string_literal: true

# The admin pages, grouped, for the admin sidebar and the phone menu. Admin pages never sit behind a Flipper flag, so every
# admin sees every page.
class AdminNavigation
  Item = Data.define(:title, :description, :path, :turbo)
  Section = Data.define(:title, :items)

  def sections
    definitions.map { |title, items| Section.new(title, items) }
  end

  private

  # Transcription first: the admin's job is running it. Email users,
  # Questions and Training progress are out of the navigation but not gone: their routes and pages still work, and adding an item here
  # brings one back.
  def definitions
    routes = Rails.application.routes.url_helpers
    {
      "Transcription" => [
        item("Recordings", "Every recording and how much of it is checked, the most unchecked first.", routes.admin_recordings_path),
        item("Assistant suggestions", "The MCP assistant's changes to the Irish: waiting, used and kept.", routes.admin_assistant_edits_path),
        item("Re-transcriptions", "Fresh transcripts from ABAIR: running, failed or waiting for review.", routes.admin_transcription_runs_path)
      ],
      "People" => [
        item("Users", "Members and sign-ups, speakers and unnamed voices, staff and API access.", routes.admin_users_path),
        item("Locations", "Where speakers and recordings are from: check, merge and geocode places.", routes.admin_locations_path)
      ],
      "Settings" => [
        item("Feature flags", "Switch features on and off (Flipper).", "/flipper", turbo: false),
        item("Jobs", "Background jobs and failures (Mission Control).", "/jobs", turbo: false),
        item("API tokens", "Your personal API tokens.", routes.admin_api_index_path)
      ]
    }
  end

  # turbo: false for the mounted engines (Flipper, Mission Control), which are
  # separate apps that Turbo Drive can't swap in.
  def item(title, description, path, turbo: true)
    Item.new(title, description, path, turbo)
  end
end
