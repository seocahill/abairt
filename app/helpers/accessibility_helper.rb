# frozen_string_literal: true

# Markup for the page basics in #258. Every helper leaves the page as it was
# when the f258_a11y_basics flag is off.
module AccessibilityHelper
  SITE_NAME = "Abairt"

  # "Dictionary · Abairt" when the page sets content_for(:page_title).
  def document_title(default)
    return default unless a11y_basics? && page_title.present?

    "#{page_title} · #{SITE_NAME}"
  end

  # lang="ga" or lang="en" on a stored line, so a screen reader reads it with
  # the right voice. Nothing for a blank value, so no empty lang element.
  def lang_attribute(code, text)
    tag.attributes(lang: code) if a11y_basics? && text.present?
  end

  # A heading level that doesn't skip levels with the flag on, and the old
  # level with it off.
  def heading_level(on, off)
    a11y_basics? ? on : off
  end
end
