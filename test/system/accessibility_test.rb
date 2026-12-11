require "application_system_test_case"

# axe audits the main pages at phone and desktop size, signed out, plus a
# recording page signed in as its owner (#261). Each page runs twice: with
# every flag at its default (off), and with the accessibility flags on.
#
# A rule that fails today is listed in KNOWN_VIOLATIONS with the open issue
# that fixes it, and skipped on the pages listed with it. Any other rule, on
# any page, fails the build. Shrink the list as each fix lands.
class AccessibilityTest < ApplicationSystemTestCase
  A11Y_FLAGS = %i[f258_a11y_basics f259_line_editing f260_accessible_player].freeze

  PASSES = {"flags off" => [], "a11y flags on" => A11Y_FLAGS}.freeze

  VIEWPORTS = {"phone" => [390, 844], "desktop" => [1440, 900]}.freeze

  PAGES = {
    home: -> { home_path },
    recordings: -> { voice_recordings_path },
    recording: -> { voice_recording_path(@recording) },
    dictionary: -> { dictionary_entries_path },
    speakers: -> { users_path },
    speaker: -> { user_path(@speaker) },
    tags: -> { tags_voice_recordings_path },
    sign_in: -> { login_path }
  }.freeze

  # pass => {rule => [issue, pages]}. Every entry names an open issue.
  # :editor is the recording page signed in as its owner.
  #
  # With the flags off, the site is as listeners see it today: #258, #259 and
  # #260 fixed these behind their flags, so they go for good when the flags
  # are on for everyone and retired (#20, the site is not accessible).
  KNOWN_VIOLATIONS = {
    "flags off" => {
      "html-has-lang" => [20, %i[home recordings recording dictionary speakers speaker tags sign_in editor]],
      "button-name" => [20, %i[home recordings recording dictionary speakers speaker tags sign_in editor]],
      "select-name" => [20, %i[recordings recording speakers tags editor]],
      "label" => [20, %i[recording editor]],
      "color-contrast" => [20, %i[home recordings]],
      "link-in-text-block" => [20, %i[home]],
      "link-name" => [274, %i[editor]]
    },
    "a11y flags on" => {
      "link-name" => [274, %i[editor]]
    }
  }.freeze

  # Leaflet's zoom buttons are sized by its CDN stylesheet, which these runs
  # don't fetch, so without it they fail target-size on a page that is fine.
  THIRD_PARTY = %w[.leaflet-control-container].freeze

  setup do
    DictionaryEntry.any_instance.stubs(:create_audio_snippet).returns(true)
    @owner = users(:one)
    @speaker = users(:speaker)
    @speaker.update!(location: locations(:belmullet), lat_lang: "54.22,-9.99")
    @recording = voice_recordings(:one)
    @recording.media.attach(io: file_fixture("a11y_clip.mp4").open, filename: "clip.mp4", content_type: "video/mp4")
    [["line one", "first line", 0.1], ["line two", "", 0.5]].each do |irish, english, start|
      DictionaryEntry.create!(voice_recording: @recording, speaker: @owner, owner: @owner,
        word_or_phrase: irish, translation: english, region_start: start, region_end: start + 0.4)
    end
  end

  teardown { A11Y_FLAGS.each { Flipper.disable(it) } }

  PASSES.each do |pass, flags|
    VIEWPORTS.each do |size, (width, height)|
      PAGES.each do |name, path|
        test "#{name} at #{size} size, #{pass}" do
          flags.each { Flipper.enable(it) }
          page.current_window.resize_to(width, height)
          audit pass, name, size, instance_exec(&path)
        end
      end
    end

    test "recording page signed in as its owner, #{pass}" do
      flags.each { Flipper.enable(it) }
      sign_in @owner
      audit pass, :editor, "desktop", voice_recording_path(@recording)
    end
  end

  # The site ignores the phone's colour scheme today (dark: needs a .dark
  # class nothing sets), so this guards the day it starts following it.
  test "home page with a dark colour scheme" do
    page.driver.browser.page.command("Emulation.setEmulatedMedia",
      features: [{name: "prefers-color-scheme", value: "dark"}])
    audit "flags off", :home, "desktop, dark", home_path
  end

  private

  def audit(pass, name, size, path)
    known = KNOWN_VIOLATIONS.fetch(pass).filter_map { |rule, (_issue, pages)| rule if name.in?(pages) }

    with_accessibility_audit_options(skipping: known, excluding: THIRD_PARTY) { visit path }

    puts "axe: #{name} (#{path}) at #{size}, #{pass}: clean" \
      "#{" apart from known #{known.join(", ")}" if known.any?}"
  end

  def sign_in(user)
    user.regenerate_login_token
    skip_accessibility_audits { visit login_with_token_path(user.login_token) }
  end
end
