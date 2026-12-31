require "test_helper"

# Flag f314_player_status: the recording page's Play starts as "Loading…" with
# a status row ready for "Couldn't load the audio", and Listen cards carry a
# spinner and the recording's title (#314). The browser side is in
# test/system/player_status_test.rb.
class PlayerStatusRenderTest < ActionDispatch::IntegrationTest
  setup do
    @recording = voice_recordings(:one)
    @recording.media.attach(io: StringIO.new("fake audio"), filename: "one.mp3", content_type: "audio/mpeg")
    voice_recordings(:two).media.attach(io: StringIO.new("fake audio"), filename: "two.mp3", content_type: "audio/mpeg")
  end

  teardown do
    Flipper.disable(:f314_player_status)
    Flipper.disable(:redesign)
  end

  test "flag off: the recording player renders as today" do
    get voice_recording_url(@recording)

    assert_response :success
    assert_select "[data-waveform-status-value]", false
    assert_select "[data-waveform-target='playButton'][disabled]:not([aria-busy])", text: "Play"
    assert_select "[data-waveform-target='status']", false
    assert_select "[data-player-icon]", false
  end

  test "flag on: Play starts as Loading…, busy, with a live status row waiting" do
    Flipper.enable(:f314_player_status)
    get voice_recording_url(@recording)

    assert_response :success
    assert_select "[data-controller='waveform'][data-waveform-status-value='true']"
    assert_select "[data-waveform-target='playButton'][disabled][aria-busy='true']", text: "Loading…" do
      assert_select "svg[data-player-icon='play'].hidden"
      assert_select "svg.animate-spin[data-player-icon='spinner'][aria-hidden='true']"
    end
    assert_select "[data-waveform-target='status'][role='status'] [data-waveform-target='statusBody'][hidden]" do
      assert_select "button[data-action='click->waveform#retry']", text: "Try again"
    end
  end

  test "flag on, recording without media: no status (the import box shows instead)" do
    Flipper.enable(:f314_player_status)
    @recording.media.purge
    @recording.update_columns(import_status: "pending")
    get voice_recording_url(@recording)

    assert_response :success
    assert_select "[data-waveform-status-value]", false
    assert_select "[data-waveform-target='status']", false
    assert_match "Import queued", response.body
  end

  test "flag on: Listen cards get a spinner and the title, in both looks" do
    Flipper.enable(:f314_player_status)
    Flipper.enable(:redesign)
    get voice_recordings_url(view: "list")
    assert_select "article[data-card-player-status-value='true'][data-card-player-title-value='#{@recording.title}']" do
      assert_select "button[aria-label='Play #{@recording.title}']"
      assert_select "svg.animate-spin.hidden[data-card-player-target='loadingIcon']"
    end

    cookies[ClassicLooksController::COOKIE] = "1"
    get voice_recordings_url(view: "list")
    assert_select "[data-card-player-status-value='true'][data-card-player-title-value='#{@recording.title}']" do
      assert_select "button[aria-label='Play #{@recording.title}']"
      assert_select "svg.animate-spin.hidden[data-card-player-target='loadingIcon']"
    end
  end

  test "flag off: Listen cards render as today" do
    Flipper.enable(:redesign)
    get voice_recordings_url(view: "list")
    assert_select "[data-card-player-status-value]", false
    assert_select "[data-card-player-target='loadingIcon']", false
    assert_select "button[aria-label='Play #{@recording.title}']"
  end
end
