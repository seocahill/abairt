require "application_system_test_case"

# The compact docked player on phones (flag f315_compact_player, #315): one
# row (Play, Previous, Replay, Next, the time and More) under a slim
# waveform, the rest in a More sheet. 640px and wider are unchanged.
class CompactPlayerTest < ApplicationSystemTestCase
  PHONE = [390, 844].freeze
  DESKTOP = [1400, 1000].freeze
  ROW = ["[data-waveform-target='playButton']", "[aria-label='Previous line']", "[aria-label='Replay line']",
    "[aria-label='Next line']", "[aria-label='More player options']"].freeze

  setup do
    %i[f315_compact_player f81_listening_controls f82_moment_links redesign].each { Flipper.enable(it) }
    @recording = voice_recordings(:two)
    @recording.dictionary_entries.each { it.update_columns(superseded_by_id: nil) }
    @recording.dictionary_entries.destroy_all
    @recording.update!(duration_seconds: 60)
    @recording.media.attach(io: File.open(silent_audio), filename: "recording.mp3", content_type: "audio/mpeg")
    @lines = (0..14).map { line(it, it * 4.0, it * 4.0 + 3.8) }
    VoiceRecording.reset_counters(@recording.id, :dictionary_entries)
  end

  teardown do
    %i[f315_compact_player f81_listening_controls f82_moment_links redesign f260_accessible_player].each { Flipper.disable(it) }
  end

  test "on a phone the bar is at most 112px: one row of 44px controls, no sideways scrolling" do
    open_recording
    assert_operator bar_height, :<=, 112
    boxes = ROW.map { rect(".rd-player #{it}") }
    boxes.each do |box|
      assert_operator box["width"], :>=, 44
      assert_operator box["height"], :>=, 44
    end
    assert_equal 1, boxes.map { it["top"].round }.uniq.size
    assert_operator evaluate_script("document.documentElement.scrollWidth"), :<=, PHONE.first
  end

  test "the time reads elapsed and total" do
    open_recording
    execute_script("#{player_js}.seekSeconds(4.3)")
    assert_selector ".rd-time", text: "1:00"
    assert_equal "0:04 / 1:00", find(".rd-time").text.squish
  end

  test "More opens the Player options sheet: Loop, Speed and Share, and 0.75× changes the speed" do
    open_recording
    more.click
    assert_equal "true", more["aria-expanded"]
    within("#player-options[role='dialog'][aria-label='Player options']") do
      assert_selector "button", text: "Loop this line"
      assert_selector "button", text: "Share at current time"
      assert_no_text "Edit line boundaries"
      assert_no_text "Show Irish"
      click_on "0.75×"
      assert_selector "button[aria-pressed='true']", text: "0.75×"
      click_on "Loop this line"
    end
    assert_equal 0.75, evaluate_script("#{player_js}.waveSurfer.backend.media.playbackRate")
    assert_equal %w[true true], all("[data-waveform-target='loopButton']", visible: :all).pluck("aria-pressed")
  end

  test "Escape closes the sheet and puts focus back on More" do
    open_recording
    more.click
    assert_selector "#player-options", visible: true
    find("#player-options button", text: "Loop this line").send_keys(:escape)
    assert_no_selector "#player-options", visible: true
    assert_equal "false", more["aria-expanded"]
    assert_equal "More player options", evaluate_script("document.activeElement.getAttribute('aria-label')")
  end

  test "a tap outside closes the sheet and puts focus back on More" do
    open_recording
    more.click
    assert_selector "#player-options", visible: true
    find("h1").click
    assert_no_selector "#player-options", visible: true
    assert_equal "More player options", evaluate_script("document.activeElement.getAttribute('aria-label')")
  end

  test "Escape in Focus closes only the sheet" do
    open_recording
    click_on "Focus"
    more.click
    find("#player-options button", text: "Loop this line").send_keys(:escape)
    assert_no_selector "#player-options", visible: true
    assert_selector "#recording-layout.rd-focus"
  end

  test "f260 and an editor: Show Irish, Show English and Edit line boundaries are in the sheet" do
    Flipper.enable(:f260_accessible_player)
    visit login_with_token_path(users(:one).login_token)
    open_recording
    assert_operator bar_height, :<=, 112
    more.click
    within("#player-options") do
      assert_text "Show Irish"
      assert_text "Show English"
      click_on "Edit line boundaries"
    end
    assert evaluate_script("#{player_js}.editModeValue")
  end

  test "a moment link: Play from takes Replay's place and the row does not wrap" do
    open_recording(path: voice_recording_path(@recording, t: 10))
    assert_selector ".rd-player [data-waveform-target='startButton']", text: "Play from 0:10"
    assert_no_selector ".rd-player [aria-label='Replay line']"
    tops = ["[data-waveform-target='playButton']", "[data-waveform-target='startButton']", "[aria-label='More player options']"]
      .map { rect(".rd-player #{it}")["top"].round }
    assert_equal 1, tops.uniq.size
  end

  test "tabbing to a line's button under the bar scrolls it clear of the bar" do
    open_recording
    execute_script(<<~JS)
      const bar = document.querySelector('.rd-player').getBoundingClientRect();
      const target = document.querySelectorAll('[id^="dictionary_entry_"] button[aria-label="Play this line"]')[8];
      window.scrollBy(0, target.getBoundingClientRect().top - (bar.top + 20));
      const all = [...document.querySelectorAll('button, a[href], input, select')].filter(e => e.getClientRects().length);
      all[all.indexOf(target) - 1].focus({ preventScroll: true });
      window.tabTarget = target;
    JS
    find(":focus").send_keys(:tab)
    sleep 0.3
    assert evaluate_script("document.activeElement === window.tabTarget")
    assert_operator rect(":focus")["bottom"], :<=, rect(".rd-player")["top"]
  end

  test "focusing a control in the bar does not scroll the page, on a phone or a desktop" do
    [PHONE, DESKTOP].each do |size|
      open_recording(size:)
      execute_script("window.scrollTo(0, 0)")
      ["[data-waveform-target='playButton']", "[aria-label='Previous line']", "[aria-label='Next line']"].each do |control|
        execute_script("document.querySelector(\".rd-player #{control}\").focus()")
        assert_equal 0, evaluate_script("window.scrollY"), "#{control} at #{size.join("x")}"
      end
    end
  end

  test "tabbing out of the sheet closes it" do
    open_recording
    more.click
    assert_selector "#player-options", visible: true
    find("#dictionary_entry_#{@lines[0].id} button[aria-label='Play this line']").execute_script("this.focus()")
    assert_no_selector "#player-options", visible: true
    assert_equal "false", more["aria-expanded"]
  end

  test "a long moment link at 360px: Play keeps its icon and More stays on screen" do
    @recording.update!(duration_seconds: 4800)
    open_recording(size: [360, 800], path: voice_recording_path(@recording, t: 50))
    assert_selector ".rd-player [data-waveform-target='startButton']", text: "Play from 0:50"
    execute_script("document.querySelector('.rd-player [data-waveform-target=\"startButton\"]').textContent = 'Play from 1:06:40'")
    assert_operator rect(".rd-player [aria-label='More player options']")["right"], :<=, 360
    assert_operator rect(".rd-player [data-waveform-target='playButton']")["width"], :<, 60
  end

  test "a short desktop window keeps the full bar" do
    open_recording(size: [1400, 450])
    assert_no_selector "[aria-label='More player options']"
    assert_selector "select[data-waveform-target='speed']"
  end

  test "on a touch-only phone the keyboard shortcuts button is hidden" do
    page.driver.browser.page.command("Emulation.setTouchEmulationEnabled", enabled: true, maxTouchPoints: 1)
    page.driver.browser.page.command("Emulation.setEmulatedMedia", features: [{name: "hover", value: "none"}])
    open_recording
    assert_no_selector "[aria-label='Keyboard shortcuts']"
  ensure
    page.driver.browser.page.command("Emulation.setTouchEmulationEnabled", enabled: false)
    page.driver.browser.page.command("Emulation.setEmulatedMedia", features: [])
  end

  test "at desktop width the bar is as before, and , and . still change the speed" do
    open_recording(size: DESKTOP)
    assert_no_selector "[aria-label='More player options']"
    assert_selector "[aria-label='Keyboard shortcuts']"
    assert_selector "select[data-waveform-target='speed']"
    assert_nil find("#player-options", visible: :all)["role"]
    find("h1").click
    find("body").send_keys(",")
    assert_equal "0.75", find("select[data-waveform-target='speed']").value
    assert_equal 0.75, evaluate_script("#{player_js}.waveSurfer.backend.media.playbackRate")
    assert_equal "0.75", find(".rd-speed-choice[aria-pressed='true']", visible: :all)["data-speed"]
  end

  test "flag off: today's bar on a phone" do
    Flipper.disable(:f315_compact_player)
    open_recording
    assert_no_selector "[aria-label='More player options']", visible: :all
    assert_no_selector "#player-options", visible: :all
    assert_selector "select[data-waveform-target='speed']"
    assert_operator bar_height, :>, 112
  end

  private

  def line(index, from, to)
    DictionaryEntry.create!(voice_recording: @recording, owner: users(:two), speaker: users(:four),
      word_or_phrase: "line #{index}", translation: "line #{index} in English, long enough to wrap on a phone",
      region_start: from, region_end: to)
  end

  def open_recording(size: PHONE, path: voice_recording_path(@recording))
    page.current_window.resize_to(*size)
    visit path
    assert_selector "#dictionary_entry_#{@lines[0].id}"
    wait_until { evaluate_script("#{player_js}?.isReady") }
  end

  def more
    find("[aria-label='More player options']")
  end

  def bar_height
    rect(".rd-player")["height"]
  end

  def rect(selector)
    evaluate_script("(() => { const r = document.querySelector(#{selector.to_json}).getBoundingClientRect(); return { top: r.top, bottom: r.bottom, right: r.right, width: r.width, height: r.height }; })()")
  end

  def player_js
    "window.Stimulus.getControllerForElementAndIdentifier(document.querySelector('[data-controller~=\"waveform\"]'), 'waveform')"
  end

  def wait_until(timeout: Capybara.default_max_wait_time * 3)
    Timeout.timeout(timeout) { sleep 0.1 until yield }
  end

  def silent_audio
    path = Rails.root.join("tmp/compact_player_60s.mp3")
    return path if path.exist?

    system("ffmpeg", "-loglevel", "error", "-y", "-f", "lavfi", "-i", "anullsrc=r=8000:cl=mono", "-t", "60", "-b:a", "8k", path.to_s, exception: true)
    path
  end
end
