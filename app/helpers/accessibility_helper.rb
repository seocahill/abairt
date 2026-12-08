# frozen_string_literal: true

# Markup for the page basics in #258. Every helper leaves the page as it was
# when the f258_a11y_basics flag is off.
module AccessibilityHelper
  SITE_NAME = "Abairt"

  # "Dictionary · Abairt" when the page sets content_for(:page_title).
  def document_title(default)
    return default unless a11y_basics? && page_title.present?

    safe_join([page_title, SITE_NAME], " · ")
  end

  # The language code for a stored line, so a screen reader reads it with the
  # right voice. Nil for a blank value, so there is no empty lang element.
  def lang_code(code, text)
    code.to_s if a11y_basics? && text.present?
  end

  # The same, as an attribute for hand-written tags.
  def lang_attribute(code, text)
    lang = lang_code(code, text)
    tag.attributes(lang:) if lang
  end

  # The tag to use with the flag on (a heading that doesn't skip a level, or
  # a plain label where a heading was misused), and the old tag with it off.
  def a11y_tag(on, off)
    a11y_basics? ? on : off
  end
end
