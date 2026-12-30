require "application_system_test_case"

# Read along that follows without fighting (flag f313_follow_along, #313), on
# a phone-sized screen in the redesign: the page moves only when the playing
# line changes, stops following once the listener scrolls, and "Back to the
# current line" brings them back.
class FollowAlongTest < ApplicationSystemTestCase
  PHONE = [390, 844].freeze
  FILLER = "placeholder English long enough to wrap over a few rows on a phone screen, so the page is taller than three screens"

  setup do
    Flipper.enable(:f81_listening_controls)
    Flipper.enable(:f313_follow_along)
    Flipper.enable(:redesign)
    @recording = voice_recordings(:two)
    @recording.dictionary_entries.each { it.update_columns(superseded_by_id: nil) }
    @recording.dictionary_entries.destroy_all
    @recording.update!(duration_seconds: 60)
    @recording.media.attach(io: File.open(silent_audio), filename: "recording.mp3", content_type: "audio/mpeg")
    # The first line is long enough to play inside for 5 seconds; then a new line every 2.5s.
    @lines = [line(0, 0.0, 6.0)] + (1..14).map { line(it, 6.0 + (it - 1) * 2.5, 6.0 + it * 2.5 - 0.1) }
    VoiceRecording.reset_counters(@recording.id, :dictionary_entries)
  end

  teardown do
    %i[f81_listening_controls f313_follow_along redesign].each { Flipper.disable(it) }
  end

  test "inside one line the page scrolls at most once" do
    open_recording
    play_line(@lines[0])
    sleep 5
    assert_operator playing_time, :<, 6.0
    assert_operator scroll_calls.size, :<=, 1
  end

  test "the highlight and aria-current move together, one line at a time" do
    open_recording
    play_line(@lines[2])
    assert_selector "#dictionary_entry_#{@lines[2].id}.waveform-active-entry[aria-current='true']"
    play_past(@lines[3].region_start + 0.2)

    assert_selector "#dictionary_entry_#{@lines[3].id}.waveform-active-entry[aria-current='true']"
    assert_no_selector "#dictionary_entry_#{@lines[2].id}.waveform-active-entry"
    assert_no_selector "#dictionary_entry_#{@lines[2].id}[aria-current]"
    assert_equal 1, all("[aria-current='true'][id^='dictionary_entry_']").size
  end

  test "a line that is already in view when it starts does not scroll the page" do
    open_recording(size: [1400, 1000])
    play_line(@lines[0])
    assert visible_in_lines?(@lines[1])
    reset_scroll_calls
    play_past(@lines[1].region_start + 0.3)

    assert_selector "#dictionary_entry_#{@lines[1].id}.waveform-active-entry"
    assert visible_in_lines?(@lines[1])
    assert_empty scroll_calls
  end

  test "scrolling while playing stops following and offers the way back" do
    open_recording
    play_line(@lines[1])
    wheel(1500)
    sleep 0.5
    left_at = scroll_y
    assert_operator left_at, :>, 1000

    sleep 5 # two line changes
    assert_in_delta left_at, scroll_y, 2
    assert_selector "button", text: "Back to the current line"

    click_on "Back to the current line"
    playing = find(".waveform-active-entry")[:id]
    assert_no_selector "button", text: "Back to the current line"
    assert_selector "##{playing}" # still there
    wait_until { visible_in_lines?(playing) }

    # Following again: the next line to start is brought into view too.
    play_past(time_of(playing).last + 0.3)
    wait_until { visible_in_lines?(find(".waveform-active-entry")[:id]) }
  end

  test "the pill sits above the player bar, centred and big enough to tap" do
    open_recording
    play_line(@lines[1])
    wheel(1500)
    pill = find("button", text: "Back to the current line")
    rect = evaluate_script(<<~JS)
      (() => {
        const pill = [...document.querySelectorAll('button')].find(b => b.textContent.includes('Back to the current line')).getBoundingClientRect();
        const bar = document.querySelector('.rd-player').getBoundingClientRect();
        return { pillBottom: pill.bottom, pillHeight: pill.height, pillCentre: pill.left + pill.width / 2, barTop: bar.top };
      })()
    JS
    assert pill.visible?
    assert_operator rect["pillBottom"], :<=, rect["barTop"]
    assert_operator rect["pillHeight"], :>=, 44
    assert_in_delta PHONE.first / 2.0, rect["pillCentre"], 2
  end

  test "Next line while following is paused brings that line into view" do
    open_recording
    play_line(@lines[1])
    wheel(1500)
    assert_selector "button", text: "Back to the current line"

    click_on "Next line"
    assert_selector "#dictionary_entry_#{@lines[2].id}.waveform-active-entry"
    assert_no_selector "button", text: "Back to the current line"
    wait_until { visible_in_lines?(@lines[2]) }
  end

  test "PageDown stops following, even with focus on the player's Pause button" do
    open_recording
    play_line(@lines[1])
    find("[data-waveform-target='playButton']").click # Pause
    find("[data-waveform-target='playButton']").click # Play again: focus stays on the button
    page.driver.browser.keyboard.type(:PageDown)
    assert_equal false, evaluate_script("#{player_js}.follower.following")
  end

  test "the right arrow key while following is paused brings the next line into view" do
    open_recording
    play_line(@lines[1])
    wheel(1500)
    assert_selector "button", text: "Back to the current line"

    execute_script("document.activeElement.blur()")
    page.driver.browser.keyboard.type(:Right)
    assert_selector "#dictionary_entry_#{@lines[2].id}.waveform-active-entry"
    assert_no_selector "button", text: "Back to the current line"
    wait_until { visible_in_lines?(@lines[2]) }
  end

  test "the pill hands its focus to the playing line" do
    open_recording
    play_line(@lines[1])
    wheel(1500)
    click_on "Back to the current line"
    playing = find(".waveform-active-entry")[:id]
    assert_equal playing, evaluate_script("document.activeElement.id")
  end

  test "a playing line not loaded while following is paused: the pill loads it" do
    later = (15..19).map { line(it, 6.0 + (it - 1) * 2.5, 6.0 + it * 2.5 - 0.1) }
    open_recording
    play_line(@lines[1])
    find("[data-waveform-target='playButton']").click # Pause
    wheel(300)
    execute_script("#{player_js}.seekSeconds(#{later.last.region_start + 0.2})")
    assert_no_selector "#dictionary_entry_#{later.last.id}"

    click_on "Back to the current line"
    assert_selector "#dictionary_entry_#{later.last.id}.waveform-active-entry[aria-current='true']"
    wait_until { visible_in_lines?(later.last) }
  end

  test "with the audio paused nothing scrolls on its own" do
    open_recording
    play_line(@lines[1])
    find("[data-waveform-target='playButton']").click
    wait_until { !evaluate_script("#{player_js}.waveSurfer.isPlaying()") }
    wheel(1200)
    sleep 0.5
    left_at = scroll_y
    sleep 3
    assert_in_delta left_at, scroll_y, 2
  end

  test "reduced motion: follow scrolls are instant and the playing line is not scaled" do
    page.driver.browser.page.command("Emulation.setEmulatedMedia", features: [{name: "prefers-reduced-motion", value: "reduce"}])
    open_recording
    play_line(@lines[1])
    wheel(1500)
    click_on "Back to the current line"

    assert_equal ["auto"], scroll_calls.pluck("behavior").uniq
    assert_no_selector ".waveform-active-entry.scale-\\[1\\.02\\]"
  end

  test "Focus follows: entering it brings the playing line back and hides the pill" do
    open_recording
    play_line(@lines[1])
    wheel(1500)
    assert_selector "button", text: "Back to the current line"

    click_on "Focus"
    assert_no_selector "button", text: "Back to the current line"
    wait_until { visible_in_lines?(find(".waveform-active-entry")[:id]) }
    wheel(300) # scrolling in Focus does not stop following
    play_past(time_of(find(".waveform-active-entry")[:id]).last + 0.3)
    assert_no_selector "button", text: "Back to the current line"
  end

  test "typing in a line's form stops following" do
    open_recording
    play_line(@lines[1])
    # A field inside the line, as its edit form has.
    execute_script(<<~JS)
      const field = document.createElement('textarea');
      document.getElementById('dictionary_entry_#{@lines[1].id}').appendChild(field);
      field.focus();
    JS
    assert_equal false, evaluate_script("#{player_js}.follower.following")
  end

  test "the old layout follows inside the lines panel" do
    Flipper.disable(:redesign)
    open_recording
    play_line(@lines[1])
    panel_wheel(1500)
    assert_selector "button", text: "Back to the current line"
    assert_operator panel_scroll, :>, 1000

    click_on "Back to the current line"
    assert_no_selector "button", text: "Back to the current line"
    wait_until { visible_in_lines?(find(".waveform-active-entry")[:id]) }
  end

  test "between lines the last line keeps its highlight, with no scroll" do
    open_recording
    play_line(@lines[2])
    find("[data-waveform-target='playButton']").click
    reset_scroll_calls
    execute_script("#{player_js}.seekSeconds(#{@lines[2].region_end + 0.05})")

    assert_selector "#dictionary_entry_#{@lines[2].id}.waveform-active-entry[aria-current='true']"
    assert_empty scroll_calls
  end

  test "a playing line not loaded yet is loaded once and then followed" do
    later = (15..19).map { line(it, 6.0 + (it - 1) * 2.5, 6.0 + it * 2.5 - 0.1) }
    open_recording
    assert_no_selector "#dictionary_entry_#{later.last.id}"
    count_loads
    play_line(@lines[1])
    execute_script("#{player_js}.seekSeconds(#{later.last.region_start + 0.2})")

    assert_selector "#dictionary_entry_#{later.last.id}.waveform-active-entry[aria-current='true']"
    assert_equal 1, evaluate_script("window.loads")
    wait_until { visible_in_lines?(later.last) }
  end

  test "searching: a playing line the search did not list gets no highlight, pill or loading" do
    Flipper.enable(:f170_search_to_moment)
    matches = 16.times.map { line("match #{it}", 50.0 + it * 0.5, 50.4 + it * 0.5) } # more than a page
    page.current_window.resize_to(*PHONE)
    visit voice_recording_path(@recording, q: "match")
    assert_selector "#dictionary_entry_#{matches.first.id}"
    assert_selector "a[rel='next']", visible: :all
    assert_no_selector "#dictionary_entry_#{@lines[5].id}"
    wait_until { evaluate_script("(() => { const p = #{player_js}; return !!(p && p.isReady && p.waveSurfer.regions && Object.keys(p.waveSurfer.regions.list).length) })()") }
    count_loads
    execute_script("#{player_js}.seekSeconds(#{@lines[5].region_start + 0.2})")
    execute_script("#{player_js}.waveSurfer.play()")
    sleep 1

    assert_no_selector ".waveform-active-entry"
    assert_no_selector "button", text: "Back to the current line"
    assert_equal 0, evaluate_script("window.loads")
  ensure
    Flipper.disable(:f170_search_to_moment)
  end

  test "flag off: no pill and no aria-current" do
    Flipper.disable(:f313_follow_along)
    open_recording
    play_line(@lines[1])
    assert_selector "#dictionary_entry_#{@lines[1].id}.waveform-active-entry"
    assert_no_selector "[data-waveform-target='followPill']", visible: :all
    assert_no_selector "[id^='dictionary_entry_'][aria-current]"
  end

  private

  def line(index, from, to)
    DictionaryEntry.create!(voice_recording: @recording, owner: users(:two), speaker: users(:four),
      word_or_phrase: "line #{index}", translation: "line #{index}, #{FILLER}", region_start: from, region_end: to)
  end

  def silent_audio
    path = Rails.root.join("tmp/follow_along_60s.mp3")
    return path if path.exist?

    system("ffmpeg", "-loglevel", "error", "-y", "-f", "lavfi", "-i", "anullsrc=r=8000:cl=mono", "-t", "60", "-b:a", "8k", path.to_s, exception: true)
    path
  end

  def open_recording(size: PHONE)
    page.current_window.resize_to(*size)
    visit voice_recording_path(@recording)
    assert_selector "#dictionary_entry_#{@lines[0].id}"
    wait_until { evaluate_script("(() => { const p = #{player_js}; return !!(p && p.isReady && p.waveSurfer.regions && Object.keys(p.waveSurfer.regions.list).length) })()") }
    reset_scroll_calls
  end

  def player_js
    "window.Stimulus.getControllerForElementAndIdentifier(document.querySelector('[data-controller~=\"waveform\"]'), 'waveform')"
  end

  # Counts the page's scrollIntoView calls from here on.
  def reset_scroll_calls
    execute_script(<<~JS)
      window.scrollCalls = [];
      if (!Element.prototype.scrollIntoView.counted) {
        const original = Element.prototype.scrollIntoView;
        Element.prototype.scrollIntoView = function(options) {
          window.scrollCalls.push(Object.assign({ id: this.id }, options));
          return original.call(this, options);
        };
        Element.prototype.scrollIntoView.counted = true;
      }
    JS
  end

  # Only the follower's: Capybara scrolls buttons into view to click them.
  def scroll_calls
    evaluate_script("window.scrollCalls").select { it["id"].start_with?("dictionary_entry_") }
  end

  def play_line(entry)
    within("#dictionary_entry_#{entry.id}") { find("button[aria-label='Play this line']").click }
    assert_selector "#dictionary_entry_#{entry.id}.waveform-active-entry"
  end

  def playing_time
    evaluate_script("#{player_js}.waveSurfer.getCurrentTime()")
  end

  def play_past(seconds)
    wait_until(10) { playing_time > seconds }
  end

  def time_of(id)
    entry = DictionaryEntry.find(id.to_s.delete_prefix("dictionary_entry_"))
    [entry.region_start, entry.region_end]
  end

  # A real wheel turn over the lines, as a listener scrolls.
  def wheel(pixels, x: PHONE.first / 2, y: 300)
    page.driver.browser.mouse.move(x:, y:).wheel(delta_y: pixels)
  end

  def panel_wheel(pixels)
    wheel(pixels, y: 700)
  end

  # Counts the lines panel's "load more" calls from here on.
  def count_loads
    execute_script(<<~JS)
      window.loads = 0;
      const element = document.querySelector('[data-controller~="infinite-scroll"]');
      const scroller = window.Stimulus.getControllerForElementAndIdentifier(element, 'infinite-scroll');
      const loadMore = scroller.loadMore.bind(scroller);
      scroller.loadMore = (...args) => { window.loads += 1; return loadMore(...args); };
    JS
  end

  def scroll_y
    evaluate_script("window.scrollY")
  end

  def panel_scroll
    evaluate_script("document.getElementById('entries-container').closest('.overflow-y-auto').scrollTop")
  end

  # Whether the line is wholly between the top and the player bar.
  def visible_in_lines?(entry_or_id)
    id = entry_or_id.is_a?(String) ? entry_or_id : "dictionary_entry_#{entry_or_id.id}"
    evaluate_script("(() => { const f = #{player_js}.follower; return f.fullyVisible(document.getElementById('#{id}')) })()")
  end

  def wait_until(seconds = Capybara.default_max_wait_time * 3)
    Timeout.timeout(seconds) { sleep 0.05 until yield }
  end
end
