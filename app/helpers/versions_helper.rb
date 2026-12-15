# frozen_string_literal: true

module VersionsHelper
  VIA_LABELS = {
    Transcription::CorrectAsr::VIA => "by the assistant",
    AssistantAttribution::VIA_TOOL => "by the assistant",
    Transcription::SuggestCorrection::VIA_ACCEPTED => "assistant's suggestion"
  }.freeze

  # Who made a change, as the version history shows it. Admins also see when it
  # came from the admin MCP assistant, which acts under the admin who signed it in.
  def version_author(version)
    name = User.find_by(id: version.whodunnit)&.name || "system"
    label = VIA_LABELS[version.via] if version.via.present? && admin_user?
    label ? "#{name} (#{label})" : name
  end
end
