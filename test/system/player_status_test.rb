require "application_system_test_case"

# The players say when the audio is loading, buffering or can't be played
# (flag f314_player_status, #314). The audio's requests are held, failed or
# let through in the browser, as a slow or broken connection would.
class PlayerStatusTest < ApplicationSystemTestCase
  PHONE = [390, 844].freeze
  FAILED = "Couldn't load the audio. Check your connection and try again."
  OFFLINE = "You're offline. It will try again when you're back online."

  setup do
    Flipper.enable(:f314_player_status)
    Flipper.enable(:redesign)
    @recording = voice_recordings(:two)
    @recording.dictionary_entries.each { it.update_columns(superseded_by_id: nil) }
    @recording.dictionary_entries.destroy_all
    @recording.update!(duration_seconds: 60)
    @recording.media.attach(io: File.open(silent_audio), filename: "recording.mp3", content_type: "audio/mpeg")
    voice_recordings(:one).media.attach(io: File.open(silent_audio), filename: "other.mp3", content_type: "audio/mpeg")
    @line = DictionaryEntry.create!(voice_recording: @recording, owner: users(:two), speaker: users(:four),
      word_or_phrase: "line one", translation: "line one", region_start: 1.0, region_end: 5.0)
    @audio = :ok
    @extras = :ok
    @audio_requests = 0
  end

  teardown do
    %i[f314_player_status redesign f125_early_play f82_moment_links].each { Flipper.disable(it) }
  end

  # ─── Recording page ───────────────────────────────────────────────────────

  test "while the audio hangs, Play reads Loading… and is busy and disabled" do
    @audio = :hang
    open_recording

    assert_selector play_button("[disabled][aria-busy='true']"), text: "Loading…"
    assert_selector play_button(" [data-player-icon='spinner']:not(.hidden)")
    assert_no_selector "[role='status'] button", text: "Try again"
  end

  test "a missing file says so in a status row, and Try again plays once the file is back" do
    @audio = :missing
    open_recording

    within("[data-waveform-target='status'][role='status']") do
      assert_text FAILED
      assert_selector "button", text: "Try again"
    end
    assert_selector play_button("[disabled]:not([aria-busy])"), text: "Play"

    @audio = :ok
    click_on "Try again"
    assert_selector play_button(":not([disabled]):not([aria-busy])"), text: "Play"
    assert_no_text FAILED
    play_button_element.click
    wait_until { evaluate_script("#{player_js}.waveSurfer.isPlaying()") }
    assert_selector play_button, text: "Pause"
  end

  test "audio that is still not playable after 20 seconds says so" do
    @audio = :hang
    open_recording
    assert_selector play_button, text: "Loading…"
    sleep 15
    assert_no_text FAILED

    assert_text FAILED, wait: 10
    assert_selector "button", text: "Try again"
  end

  test "buffering while playing shows Buffering… with the spinner, then Pause again" do
    open_recording
    play_button_element.click
    wait_until { evaluate_script("#{player_js}.waveSurfer.isPlaying()") }

    execute_script("#{player_js}.waveSurfer.backend.media.dispatchEvent(new Event('waiting'))")
    assert_selector play_button("[aria-busy='true']:not([disabled])"), text: "Buffering…"
    assert_selector play_button(" [data-player-icon='spinner']:not(.hidden)")

    execute_script("#{player_js}.waveSurfer.backend.media.dispatchEvent(new Event('playing'))")
    assert_selector play_button(":not([aria-busy])"), text: "Pause"
    assert_selector play_button(" [data-player-icon='spinner'].hidden"), visible: :all

    play_button_element.click # pauses
    assert_selector play_button, text: "Play"
  end

  test "offline: the offline message, and back online it tries again by itself" do
    @audio = :hang
    open_recording
    page.driver.browser.network.offline = true

    assert_text OFFLINE
    @audio = :ok
    page.driver.browser.network.offline = false

    assert_selector play_button(":not([disabled])"), text: "Play"
    assert_no_text OFFLINE
  end

  test "Try again keeps the listener's place" do
    open_recording
    wait_until { evaluate_script("#{player_js}?.isReady") }
    execute_script("#{player_js}.seekSeconds(30)")
    execute_script("#{player_js}.waveSurfer.backend.media.dispatchEvent(new Event('error'))")
    assert_text FAILED

    click_on "Try again"
    assert_selector play_button(":not([disabled])"), text: "Play"
    wait_until { evaluate_script("#{player_js}.currentTime()").between?(29.5, 30.5) }
  end

  test "early play (on for everyone): a missing file says so, and Try again plays once it is back" do
    Flipper.enable(:f125_early_play)
    @audio = :missing
    open_recording
    assert_text FAILED

    @audio = :ok
    click_on "Try again"
    assert_selector play_button(":not([disabled])"), text: "Play"
    play_button_element.click
    wait_until { evaluate_script("#{player_js}.waveSurfer.isPlaying()") }
  end

  test "Try again keeps keyboard focus: on the button while it tries, then on Play" do
    @audio = :hang
    open_recording
    execute_script("#{player_js}.failLoading()")
    find("button", text: "Try again").click
    assert_text "Trying again…"
    assert_equal "Try again", evaluate_script("document.activeElement.textContent.trim()")

    @audio = :ok
    execute_script("#{player_js}.failLoading()")
    find("button", text: "Try again").click
    assert_selector play_button(":not([disabled])"), text: "Play"
    assert_equal "playButton", evaluate_script("document.activeElement.dataset.waveformTarget")
  end

  test "failing again after Try again does not retry by itself" do
    @audio = :missing
    open_recording
    assert_text FAILED
    click_on "Try again"
    assert_text FAILED
    requests = @audio_requests
    sleep 3
    assert_equal requests, @audio_requests
  end

  test "a moment link: a failure hides Play from, and Try again keeps the listener's place" do
    Flipper.enable(:f82_moment_links)
    open_recording(path: voice_recording_path(@recording, t: 10))
    assert_selector "[data-waveform-target='startButton']", text: "Play from 0:10"
    execute_script("#{player_js}.seekSeconds(40)")
    execute_script("#{player_js}.waveSurfer.backend.media.dispatchEvent(new Event('error'))")
    assert_text FAILED
    assert_no_selector "[data-waveform-target='startButton']"

    click_on "Try again"
    assert_selector play_button(":not([disabled])"), text: "Play"
    wait_until { evaluate_script("#{player_js}?.isReady") }
    sleep 0.3
    assert_in_delta 40, evaluate_script("#{player_js}.currentTime()"), 0.6
    assert_no_selector "[data-waveform-target='startButton']"
  end

  test "peaks that hang do not hold the audio back" do
    Waveform.stubs(:version_for).returns(1)
    @extras = :hang
    open_recording
    assert_selector play_button(":not([disabled])"), text: "Play", wait: 15
    assert_no_text FAILED
  end

  test "failing peaks and lines show no message, and the audio still plays" do
    Waveform.stubs(:version_for).returns(1)
    @extras = :fail
    open_recording
    assert_selector play_button(":not([disabled])"), text: "Play"
    play_button_element.click
    wait_until { evaluate_script("#{player_js}.waveSurfer.isPlaying()") }
    assert_no_text FAILED
  end

  test "with early play, Loading… ends when the audio can play" do
    Flipper.enable(:f125_early_play)
    open_recording
    assert_selector play_button(":not([disabled]):not([aria-busy])"), text: "Play"
  end

  test "on a phone the status row sits under the controls, full width, with a 44px Try again" do
    @audio = :missing
    open_recording(size: PHONE)
    assert_text FAILED
    sizes = evaluate_script(<<~JS)
      (() => {
        const row = document.querySelector('[data-waveform-target="statusBody"]').getBoundingClientRect();
        const controls = document.querySelector('[data-waveform-target="playButton"]').parentElement.getBoundingClientRect();
        const retry = [...document.querySelectorAll('button')].find(b => b.textContent.includes('Try again')).getBoundingClientRect();
        return { rowTop: row.top, controlsBottom: controls.bottom, rowWidth: row.width, controlsWidth: controls.width, retry: retry.height };
      })()
    JS
    assert_operator sizes["rowTop"], :>=, sizes["controlsBottom"] - 1
    assert_operator sizes["rowWidth"], :>=, sizes["controlsWidth"]
    assert_operator sizes["retry"], :>=, 44
  end

  test "a video: the same status, and Try again loads the same video again" do
    @recording.media.attach(io: File.open(silent_video), filename: "recording.webm", content_type: "video/webm")
    @audio = :missing
    open_recording
    assert_text FAILED

    @audio = :ok
    click_on "Try again"
    assert_selector play_button(":not([disabled])"), text: "Play"
    assert_selector "video[data-waveform-target='video']", visible: :all
    play_button_element.click
    wait_until { evaluate_script("#{player_js}.waveSurfer.isPlaying()") }
  end

  test "flag off: Play and no status row, as before" do
    Flipper.disable(:f314_player_status)
    @audio = :missing
    open_recording

    assert_selector play_button, text: "Play"
    assert_no_selector "[data-waveform-target='status']"
    assert_no_text FAILED
  end

  # ─── Listen cards ─────────────────────────────────────────────────────────

  test "a card whose audio fails goes back to Play and says Couldn't play" do
    @audio = :missing
    open_listen
    within(card) do
      find("button[aria-label='Play #{@recording.title}']").click
      assert_selector "[data-card-player-target='time']", text: "Couldn't play"
      assert_selector "[data-card-player-target='playIcon']:not(.hidden)", visible: :all
      assert_selector "[data-card-player-target='pauseIcon'].hidden", visible: :all
      assert_selector "[data-card-player-target='loadingIcon'].hidden", visible: :all
      assert_selector "button[aria-label='Play #{@recording.title}']:not([aria-busy])"
    end
  end

  test "a card shows the spinner until the audio plays, and Pause only once it does" do
    @audio = :hang
    open_listen
    within(card) do
      find("button[aria-label='Play #{@recording.title}']").click
      assert_selector "button[aria-label='Loading #{@recording.title}'][aria-busy='true']"
      assert_selector "[data-card-player-target='loadingIcon']:not(.hidden)", visible: :all
      sleep 1
      assert_selector "[data-card-player-target='pauseIcon'].hidden", visible: :all
    end
  end

  test "a card that waits for data while playing shows the spinner, then Pause" do
    open_listen
    within(card) do
      find("button[aria-label='Play #{@recording.title}']").click
      assert_selector "button[aria-label='Pause #{@recording.title}']"
    end
    audio = "window.Stimulus.getControllerForElementAndIdentifier(document.querySelector(\"#{card}\"), 'card-player').audio"
    execute_script("#{audio}.dispatchEvent(new Event('waiting'))")
    within(card) do
      assert_selector "button[aria-label='Loading #{@recording.title}'][aria-busy='true']"
      assert_selector "[data-card-player-target='loadingIcon']:not(.hidden)", visible: :all
    end
    execute_script("#{audio}.dispatchEvent(new Event('playing'))")
    within(card) { assert_selector "button[aria-label='Pause #{@recording.title}']:not([aria-busy])" }
  end

  test "a card that plays shows Pause, and tapping again pauses" do
    open_listen
    within(card) do
      find("button[aria-label='Play #{@recording.title}']").click
      assert_selector "button[aria-label='Pause #{@recording.title}']:not([aria-busy])"
      assert_selector "[data-card-player-target='pauseIcon']:not(.hidden)", visible: :all
      find("button[aria-label='Pause #{@recording.title}']").click
      assert_selector "button[aria-label='Play #{@recording.title}']"
    end
  end

  test "flag off: the card has no spinner and is named as before" do
    Flipper.disable(:f314_player_status)
    open_listen
    within(card) do
      assert_selector "button[aria-label='Play #{@recording.title}']"
      assert_no_selector "[data-card-player-target='loadingIcon']", visible: :all
    end
  end

  private

  def open_recording(size: [1400, 1000], path: voice_recording_path(@recording))
    page.current_window.resize_to(*size)
    stub_requests
    visit path
    assert_selector "#dictionary_entry_#{@line.id}"
    wait_until { connected?("[data-controller~='waveform']", "waveform") }
  end

  def open_listen
    page.current_window.resize_to(*PHONE)
    stub_requests
    visit voice_recordings_path(view: "list")
    assert_selector card
    wait_until { connected?(card, "card-player") }
  end

  # The page's markup arrives before its JavaScript: a test that drives a
  # player waits until Stimulus has connected its controller (#327).
  def connected?(selector, identifier)
    evaluate_script(<<~JS)
      (() => {
        const element = document.querySelector(#{selector.to_json});
        return !!(element && window.Stimulus && window.Stimulus.getControllerForElementAndIdentifier(element, #{identifier.to_json}));
      })()
    JS
  end

  def card
    "article[data-card-player-url-value]:has(a[href='#{voice_recording_path(@recording)}'])"
  end

  # Holds (hang), fails (missing: 404) or lets through the audio; fails the
  # peaks and lines when @extras is :fail, holds the peaks when it is :hang. Read at each request, so a test can
  # switch the audio back on.
  def stub_requests
    browser = page.driver.browser
    browser.network.intercept
    browser.on(:request) do |request|
      if request.match?(%r{/rails/active_storage/})
        @audio_requests += 1
        case @audio
        when :hang then request.status = :held # never answered, as on a dead connection
        when :missing then request.respond(responseCode: 404, body: "")
        else request.continue
        end
      elsif request.match?(%r{/peaks|/regions}) && @extras == :fail
        request.respond(responseCode: 500, body: "")
      elsif request.match?(%r{/peaks}) && @extras == :hang
        request.status = :held
      else
        request.continue
      end
    end
  end

  def play_button(state = "")
    "[data-waveform-target='playButton']#{state}"
  end

  def play_button_element
    find(play_button)
  end

  def player_js
    "window.Stimulus.getControllerForElementAndIdentifier(document.querySelector('[data-controller~=\"waveform\"]'), 'waveform')"
  end

  def wait_until(timeout: Capybara.default_max_wait_time * 3)
    Timeout.timeout(timeout) { sleep 0.1 until yield }
  end

  def silent_video
    path = Rails.root.join("tmp/player_status_10s.webm")
    return path if path.exist?

    system("ffmpeg", "-loglevel", "error", "-y", "-f", "lavfi", "-i", "color=c=black:s=160x90:d=10", "-f", "lavfi", "-i", "anullsrc=r=48000:cl=mono",
      "-t", "10", "-c:v", "libvpx", "-c:a", "libopus", path.to_s, exception: true)
    path
  end

  def silent_audio
    path = Rails.root.join("tmp/player_status_60s.mp3")
    return path if path.exist?

    system("ffmpeg", "-loglevel", "error", "-y", "-f", "lavfi", "-i", "anullsrc=r=8000:cl=mono", "-t", "60", "-b:a", "8k", path.to_s, exception: true)
    path
  end
end
