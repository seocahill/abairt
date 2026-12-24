require "test_helper"
require "capybara/cuprite"

# Pages driven in headless Chrome, for what only runs in the browser (the
# player and its read-along). Run with bin/rails test:system; CI runs them
# after the rest. Cuprite talks to Chrome directly (CDP), so only Chrome is
# needed: no driver binary to keep in step with it.
class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  driven_by :cuprite, screen_size: [1400, 1000], options: {
    process_timeout: 30,
    timeout: 15,
    browser_options: {
      "autoplay-policy" => "no-user-gesture-required",
      "mute-audio" => nil,
      # CI runners: Ubuntu's AppArmor can refuse Chrome's sandbox, and /dev/shm is small.
      "no-sandbox" => nil,
      "disable-dev-shm-usage" => nil
    }
  }
end
