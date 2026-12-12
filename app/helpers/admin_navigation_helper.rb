# frozen_string_literal: true

module AdminNavigationHelper
  LINK_CLASS = "flex items-center min-h-12 md:min-h-9 px-2 md:px-3 rounded-lg text-base md:text-sm"
  CURRENT_CLASS = "bg-moss text-white font-medium"
  OTHER_CLASS = "text-moss-line hover:bg-moss hover:text-white"

  # A link in the admin menu, marked when it is the page being shown or a page
  # under it (a user's edit page marks Users). The inbox only marks itself.
  def admin_nav_link(title, path, exact: false, turbo: true)
    current = exact ? request.path == path : admin_nav_current?(path)
    link_to title, path,
      class: [LINK_CLASS, current ? CURRENT_CLASS : OTHER_CLASS],
      aria: {current: (current ? "page" : nil)},
      data: {turbo: (turbo ? nil : false)}
  end

  # How much is waiting on a person (AdminInbox), for the badge on Inbox.
  # Counted once per page, whether the sidebar, the phone menu or both show it.
  def admin_waiting_count
    @admin_waiting_count ||= AdminInbox.new.count
  end

  private

  def admin_nav_current?(path)
    request.path == path || request.path.start_with?("#{path}/")
  end
end
