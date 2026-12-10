require "test_helper"

# Flag f260_accessible_player: named, easy-to-hit player controls, captions on
# videos, Show Irish / Show English and the "Line N of M" announcement (#260).
class AccessiblePlayerTest < ActionDispatch::IntegrationTest
  setup do
    @owner = users(:one)
    @recording = voice_recordings(:one)
    @recording.media.attach(io: StringIO.new("fake audio"), filename: "one.mp3", content_type: "audio/mpeg")
    @line = DictionaryEntry.create!(voice_recording: @recording, speaker: @owner, owner: @owner,
      word_or_phrase: "test line alpha", translation: "first test line", region_start: 1.0, region_end: 2.5)
    @untranslated = DictionaryEntry.create!(voice_recording: @recording, speaker: @owner, owner: @owner,
      word_or_phrase: "test line beta", translation: "", region_start: 3.0, region_end: 4.0)
    DictionaryEntry.any_instance.stubs(:create_audio_snippet).returns(true)
  end

  teardown do
    Flipper.disable(:f260_accessible_player)
    Flipper.disable(:f81_listening_controls)
    Flipper.disable(:f258_a11y_basics)
  end

  test "flag off: the player renders as today" do
    sign_in
    get voice_recording_url(@recording)
    assert_response :success
    assert_select "label[for='waveform-speed']", false
    assert_select "input[type=range][aria-label]", false
    assert_select "input[type=range].appearance-none.h-1\\.5"
    assert_select "button[title='Fit full recording to screen']:not([aria-label])"
    assert_select "button[title='Edit segment boundaries']:not([aria-pressed])"
    assert_select "#waveform-captions", false
    assert_select "track", false
    assert_select "[data-waveform-target='showIrish']", false
    assert_select "[data-waveform-target='announcer']", false
    assert_select "[data-line-language]", false
    assert_select "#dictionary_entry_#{@line.id} .min-w-0", false
  end

  test "flag on: every player control has a name" do
    sign_in
    Flipper.enable(:f260_accessible_player)
    get voice_recording_url(@recording)
    assert_response :success
    assert_select "label[for='waveform-speed']", text: "Speed"
    assert_select "select#waveform-speed"
    assert_select "input[type=range][aria-label='Zoom waveform'].h-6"
    assert_select "button[aria-label='Fit whole recording'].min-w-\\[44px\\].min-h-\\[44px\\]"
    assert_select "button[aria-label='Edit line boundaries'][aria-pressed='false'].min-h-\\[44px\\]"
    assert_select "button[data-waveform-target='playButton'].min-h-\\[44px\\]"
  end

  test "flag on: labels also hold when f258 is on" do
    sign_in
    Flipper.enable(:f260_accessible_player)
    Flipper.enable(:f258_a11y_basics)
    get voice_recording_url(@recording)
    assert_select "label[for='waveform-speed']", 1
    assert_select "input[type=range][aria-label='Zoom waveform']", 1
  end

  test "flag on: Show Irish and Show English on the recording page, and lines say their language" do
    Flipper.enable(:f260_accessible_player)
    get voice_recording_url(@recording)
    assert_response :success
    assert_select "label", text: "Show Irish" do
      assert_select "input[type=checkbox][data-waveform-target='showIrish'][checked]"
    end
    assert_select "label", text: "Show English" do
      assert_select "input[type=checkbox][data-waveform-target='showEnglish'][checked]"
    end
    assert_select "#dictionary_entry_#{@line.id} p[data-line-language='ga'].in-\\[\\.hide-irish\\]\\:hidden", text: "test line alpha"
    assert_select "#dictionary_entry_#{@line.id} p[data-line-language='en'].in-\\[\\.hide-english\\]\\:hidden", text: "first test line"
  end

  test "flag on: each line's play button and meta row controls are 44px and the line can't overflow" do
    sign_in
    Flipper.enable(:f260_accessible_player)
    Flipper.enable(:f82_moment_links)
    get voice_recording_url(@recording)
    assert_select "#dictionary_entry_#{@line.id} .flex-1.min-w-0"
    assert_select "#dictionary_entry_#{@line.id} button[aria-label='Play this line'].min-w-\\[44px\\].min-h-\\[44px\\]"
    assert_select "#dictionary_entry_#{@line.id} button[data-controller='share-link'].min-h-\\[44px\\].min-w-\\[44px\\]" do
      assert_select "span.sr-only.sm\\:not-sr-only", text: "Copy link to this line"
    end
    assert_select "#dictionary_entry_#{@line.id} .flex-wrap button[data-action='click->inline-edit#edit'].min-h-\\[44px\\]"
    assert_select "button[data-share-link-use-current-time-value='true'].min-h-\\[44px\\]" do
      assert_select "span.sr-only", false
    end
  ensure
    Flipper.disable(:f82_moment_links)
  end

  test "flag on: the line announcer is there only with the listening controls" do
    Flipper.enable(:f260_accessible_player)
    get voice_recording_url(@recording)
    assert_select "[data-waveform-target='announcer']", false

    Flipper.enable(:f81_listening_controls)
    get voice_recording_url(@recording)
    assert_select "[data-waveform-target='announcer'][aria-live='polite'][role='status'].sr-only", 1
  end

  test "flag on, audio recording: no captions" do
    Flipper.enable(:f260_accessible_player)
    get voice_recording_url(@recording)
    assert_select "video", false
    assert_select "track", false
    assert_select "#waveform-captions", false
  end

  test "flag on, video with timed lines: Irish and English tracks and a Captions select" do
    Flipper.enable(:f260_accessible_player)
    attach_video
    get voice_recording_url(@recording)
    assert_response :success
    assert_select "video[data-waveform-target='video'][crossorigin='anonymous']" do
      assert_select "track", 2
      assert_select "track[kind='subtitles'][srclang='ga'][label='Gaeilge']:not([default])[src='#{subtitles_voice_recording_path(@recording, lang: "ga")}']"
      assert_select "track[kind='subtitles'][srclang='en'][label='English']:not([default])[src='#{subtitles_voice_recording_path(@recording, lang: "en")}']"
    end
    assert_select "label[for='waveform-captions']", text: "Captions"
    assert_select "select#waveform-captions[data-action='change->waveform#changeCaptions'] option", 3
    assert_select "select#waveform-captions option[value='ga'][selected]", text: "Gaeilge"
    assert_select "select#waveform-captions option[value='en']", text: "English"
    assert_select "select#waveform-captions option[value='off']", text: "Off"
  end

  test "flag off, video: no tracks or Captions select" do
    attach_video
    get voice_recording_url(@recording)
    assert_select "video[data-waveform-target='video']"
    assert_select "track", false
    assert_select "#waveform-captions", false
  end

  test "flag on, video with no timed lines yet: no tracks or Captions select" do
    Flipper.enable(:f260_accessible_player)
    attach_video
    @recording.dictionary_entries.update_all(region_start: nil, region_end: nil)
    get voice_recording_url(@recording)
    assert_select "video[data-waveform-target='video']"
    assert_select "track", false
    assert_select "#waveform-captions", false
  end

  test "captionable? needs a video and a line with a start and an end" do
    assert_not @recording.captionable?
    attach_video
    assert @recording.reload.captionable?
    @recording.dictionary_entries.update_all(region_end: nil)
    assert_not @recording.captionable?
  end

  test "subtitles skip lines without times instead of failing" do
    DictionaryEntry.create!(voice_recording: @recording, speaker: @owner, owner: @owner,
      word_or_phrase: "test line untimed", translation: "no times", region_start: nil, region_end: nil)
    DictionaryEntry.create!(voice_recording: @recording, speaker: @owner, owner: @owner,
      word_or_phrase: "test line half", translation: "no end", region_start: 5.0, region_end: nil)

    get subtitles_voice_recording_url(@recording, lang: "ga")
    assert_response :success
    assert_equal "text/vtt; charset=utf-8", response.headers["Content-Type"]
    assert response.body.start_with?("WEBVTT")
    assert_includes response.body, "00:00:01.000 --> 00:00:02.500\ntest line alpha"
    assert_includes response.body, "00:00:03.000 --> 00:00:04.000\ntest line beta"
    assert_not_includes response.body, "untimed"
    # Each cue's number sits directly above its timing line, as WebVTT expects.
    assert_includes response.body, "\n1\n00:00:01.000 --> 00:00:02.500\n"
    assert_includes response.body, "\n2\n00:00:03.000 --> 00:00:04.000\n"
    assert_not_includes response.body, "half"
  end

  test "English subtitles keep a cue for a line with no translation, with nothing in it" do
    get subtitles_voice_recording_url(@recording, lang: "en")
    assert_response :success
    assert_includes response.body, "00:00:01.000 --> 00:00:02.500\nfirst test line"
    assert_match(/00:00:03\.000 --> 00:00:04\.000\n\n/, response.body)
    assert_no_match(/test line beta/, response.body)
  end

  test "subtitles send a valid filename header for a title with spaces and accents" do
    @recording.update_columns(title: "Café talk")
    get subtitles_voice_recording_url(@recording, lang: "ga")
    assert_response :success
    assert_match(/\Ainline; filename="Cafe talk_ga\.vtt"; filename\*=UTF-8''Caf%C3%A9%20talk_ga\.vtt\z/,
      response.headers["Content-Disposition"])
  end

  test "the flag is registered and described" do
    assert_includes YAML.load_file(Rails.root.join("config/flipper_descriptions.yml")).keys, "f260_accessible_player"
  end

  private

  def attach_video
    @recording.media.attach(io: StringIO.new("fake video"), filename: "one.mp4", content_type: "video/mp4")
    @recording.reload
  end

  def sign_in
    ApplicationController.any_instance.stubs(:current_user).returns(@owner)
  end
end
