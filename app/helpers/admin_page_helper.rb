# frozen_string_literal: true

# The shared pieces of an admin page, so every admin page looks like one set:
# the page header, the filter tabs and the buttons. The table style is the
# .admin-table utility in app/assets/tailwind/application.css.
module AdminPageHelper
  FILTER_CLASS = "inline-flex items-center min-h-9 px-3 rounded-full text-sm"
  FILTER_CURRENT_CLASS = "bg-moss text-white"
  FILTER_OTHER_CLASS = "bg-paper-2 text-ink-2 hover:bg-rule"

  BUTTON_CLASS = "inline-flex items-center justify-center min-h-9 px-4 rounded-lg text-sm font-medium whitespace-nowrap"
  BUTTON_COLORS = {
    primary: "bg-moss text-white hover:bg-moss-deep",
    secondary: "bg-paper-2 text-ink-2 hover:bg-rule",
    positive: "bg-green-600 text-white hover:bg-green-700",
    danger: "bg-red-600 text-white hover:bg-red-700"
  }.freeze

  # The top of an admin page: an optional link back to the page above it, the
  # title, an optional one-line subtitle, and the page's actions (the block)
  # on the right, or under the title on a phone.
  #   back: ["Users", admin_users_path]
  def admin_page_header(title, subtitle: nil, back: nil, &actions)
    render "admin/page_header", title:, subtitle:, back:, actions: (capture(&actions) if actions)
  end

  # One filter or view tab; the current one is filled in moss green. A
  # positive `count` shows as a badge, named for screen readers by
  # `count_label` ("2 failed").
  def admin_filter_link(label, path, current:, count: nil, count_label: nil)
    link_to path,
      class: [FILTER_CLASS, current ? FILTER_CURRENT_CLASS : FILTER_OTHER_CLASS],
      aria: {current: (current ? "true" : nil)} do
      safe_join([label, (admin_filter_badge(count, count_label) if count.to_i.positive?)])
    end
  end

  def admin_filter_badge(count, label)
    tag.span(class: "ml-1.5 rounded-full bg-gorse px-2 py-0.5 text-xs font-semibold tabular-nums text-moss-deep") do
      safe_join([count, (tag.span(" #{label}", class: "sr-only") if label)])
    end
  end

  # Classes for a link_to, button_to or submit styled as an admin button.
  def admin_button_class(kind = :primary)
    [BUTTON_CLASS, BUTTON_COLORS.fetch(kind)].join(" ")
  end
end
