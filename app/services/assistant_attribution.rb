# frozen_string_literal: true

# Records an edit made through the admin MCP assistant against the admin who
# connected it, marked as the assistant's, so the history names the person and
# not "system". McpController is an API controller, so PaperTrail's whodunnit
# isn't set for it. PaperTrail restores the previous request state when the
# block ends or raises, so nothing leaks into the next call.
#
#   AssistantAttribution.as(admin) { entry.update!(translation: "…") }
#   AssistantAttribution.as(admin, via: Transcription::CorrectAsr::VIA) { entry.update!(word_or_phrase: "…") }
module AssistantAttribution
  # How an assistant write is marked in PaperTrail's `via`. Changes to the
  # Irish keep Transcription::CorrectAsr::VIA ("mcp"), which the admin
  # Assistant edits page lists; every other write is "mcp_tool", so that page
  # isn't filled with rows whose Irish didn't change.
  VIA_TOOL = "mcp_tool"

  module_function

  def as(user, via: VIA_TOOL, &)
    PaperTrail.request(whodunnit: user.id.to_s, controller_info: {via:}, &)
  end
end
