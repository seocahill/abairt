require "test_helper"

# Flag f313_follow_along: the player follows the playing line without
# fighting the listener, with a "Back to the current line" pill (#313). The
# behaviour is in test/system/follow_along_test.rb; this checks the page.
class FollowAlongPageTest < ActionDispatch::IntegrationTest
  setup do
    @recording = voice_recordings(:one)
    @recording.media.attach(io: StringIO.new("fake audio"), filename: "one.mp3", content_type: "audio/mpeg")
  end

  teardown do
    Flipper.disable(:f313_follow_along)
    Flipper.disable(:redesign)
  end

  test "flag off: the player renders as today" do
    get voice_recording_url(@recording)
    assert_response :success
    assert_select "[data-waveform-follow-value]", false
    assert_select "[data-waveform-target='followPill']", false
  end

  test "flag on: the player follows and has the pill, in the old layout's blue" do
    Flipper.enable(:f313_follow_along)
    get voice_recording_url(@recording)
    assert_select "[data-controller='waveform'][data-waveform-follow-value='true']:not([data-waveform-searching-value])"
    assert_select "[data-waveform-target='followPill'].hidden.fixed button[type=button][data-action='click->waveform#resumeFollow'].min-h-11.bg-blue-600",
      text: "Back to the current line"
  end

  test "flag on in the redesign: the pill is the pressed Focus button's gorse" do
    Flipper.enable(:f313_follow_along)
    Flipper.enable(:redesign)
    get voice_recording_url(@recording)
    assert_select ".rd-player [data-waveform-target='followPill'] button.bg-gorse.text-moss-deep.rounded-full", text: "Back to the current line"
  end

  test "flag on while searching: the player knows only matching lines are listed" do
    Flipper.enable(:f313_follow_along)
    get voice_recording_url(@recording, q: "anything")
    assert_select "[data-waveform-follow-value='true'][data-waveform-searching-value='true']"
  end

  test "the follow-along module is preloaded with the player" do
    get voice_recording_url(@recording)
    assert(css_select("link[rel=modulepreload]").pluck("href").any? { it.include?("/lib/follow_along-") })
  end
end
