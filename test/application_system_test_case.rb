require "test_helper"
require "capybara/cuprite"

# System tests drive headless Chrome through Cuprite (the Chrome DevTools
# Protocol, so there is no chromedriver to keep in step with Chrome).
# capybara_accessibility_audit runs axe after every visit and click and fails
# the test on a WCAG 2.2 AA violation (#261).
class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  CHROME_MISSING = "Chrome is not installed, so system tests can't run. " \
    "Install Chrome or Chromium, or set BROWSER_PATH."

  # Only the app server resolves: recording media, map tiles and CDN
  # stylesheets are never fetched, so a run doesn't depend on the network.
  OFFLINE = "MAP * ~NOTFOUND, EXCLUDE 127.0.0.1, EXCLUDE localhost"

  # A failed audit names the page it failed on.
  class AccessibilityReporter < CapybaraAccessibilityAudit::RaiseReporter
    def report(results)
      @test.assert results.violations.empty?, -> { "#{@test.page.current_url}\n#{results.failure_message}" }
    end
  end

  driven_by :cuprite, screen_size: [1440, 900], options: {
    browser_options: {"no-sandbox" => nil, "no-proxy-server" => nil, "host-resolver-rules" => OFFLINE},
    process_timeout: 30,
    timeout: 30
  }

  self.accessibility_audit_reporter = AccessibilityReporter
  accessibility_audit_options.according_to = %i[wcag2a wcag2aa wcag21a wcag21aa wcag22aa]

  def self.chrome_available?
    path = ENV["BROWSER_PATH"].presence || Ferrum::Browser::Options::Chrome.options.detect_path
    path.present? && File.executable?(path)
  end

  # Skipped locally without Chrome, but never on CI, where a skip would turn
  # the accessibility gate green without auditing anything.
  setup do
    next if self.class.chrome_available?

    ENV["CI"].present? ? flunk(CHROME_MISSING) : skip(CHROME_MISSING)
  end
end
