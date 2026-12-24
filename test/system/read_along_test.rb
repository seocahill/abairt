require "application_system_test_case"

# The read-along in the browser, on the shape of recording 120 around 146s:
# while the line spoken there plays, the player highlights the line whose
# region starts latest among those it is in. A repeat placed over it took
# over until it was superseded; two people speaking at once both stay.
class ReadAlongTest < ApplicationSystemTestCase
  include RepeatedLines

  setup do
    build_repeated_lines
    @recording.media.attach(io: File.open(silent_audio), filename: "recording.mp3", content_type: "audio/mpeg")
    Flipper.enable(:f81_listening_controls)
  end

  # A silent recording long enough to reach 146s, made once per run.
  def silent_audio
    path = Rails.root.join("tmp/read_along_160s.mp3")
    return path if path.exist?

    system("ffmpeg", "-loglevel", "error", "-y", "-f", "lavfi", "-i", "anullsrc=r=8000:cl=mono", "-t", "160", "-b:a", "8k", path.to_s, exception: true)
    path
  end

  def open_recording
    visit voice_recording_path(@recording)
    assert_selector "#dictionary_entry_#{@spoken.id}"
    wait_for_regions
  end

  # The entry ids of the player's regions, once they are loaded.
  def region_ids
    evaluate_script(<<~JS)
      (() => {
        const element = document.querySelector('[data-controller~="waveform"]');
        const player = window.Stimulus.getControllerForElementAndIdentifier(element, 'waveform');
        const regions = player && player.isReady && player.waveSurfer.regions && player.waveSurfer.regions.list;
        return regions ? Object.values(regions).map(region => region.data.id) : [];
      })()
    JS
  end

  def wait_for_regions
    Timeout.timeout(Capybara.default_max_wait_time * 3) { sleep 0.1 while region_ids.empty? }
  end

  def play_line(entry)
    within("#dictionary_entry_#{entry.id}") { find("button[aria-label='Play this line']").click }
  end

  def highlighted
    find(".waveform-active-entry")[:id]
  end

  # Waits until playback has gone past `seconds`, so the highlight is the
  # one shown while playing, not just where the line starts.
  def play_past(seconds)
    script = <<~JS
      (() => {
        const element = document.querySelector('[data-controller~="waveform"]');
        const player = window.Stimulus.getControllerForElementAndIdentifier(element, 'waveform');
        return player.waveSurfer.getCurrentTime();
      })()
    JS
    Timeout.timeout(Capybara.default_max_wait_time * 3) { sleep 0.05 while evaluate_script(script) < seconds }
  end

  test "before the repeat is superseded, it takes over the line spoken there" do
    open_recording
    play_line(@spoken)
    play_past(146.8)

    assert_selector "#dictionary_entry_#{@repeat.id}.waveform-active-entry"
  end

  test "once it is superseded, the line spoken there is the one highlighted" do
    Transcription::AcceptSupersession.call(proposed_supersession, by: users(:admin))

    open_recording
    assert_not_includes region_ids, @repeat.id
    assert_no_selector "#dictionary_entry_#{@repeat.id}"
    play_line(@spoken)
    play_past(146.8)

    assert_selector "#dictionary_entry_#{@spoken.id}.waveform-active-entry"
    assert_equal "dictionary_entry_#{@spoken.id}", highlighted
  end

  test "two people speaking at once both stay in the read-along" do
    Transcription::AcceptSupersession.call(proposed_supersession, by: users(:admin))

    open_recording
    assert_includes region_ids, @first_voice.id
    assert_includes region_ids, @second_voice.id
    play_line(@first_voice)
    assert_selector "#dictionary_entry_#{@first_voice.id}.waveform-active-entry"
    play_line(@second_voice)
    assert_selector "#dictionary_entry_#{@second_voice.id}.waveform-active-entry"
  end
end
