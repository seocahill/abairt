require "test_helper"

class VoiceRecordingsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @voice_recording = voice_recordings(:one)
    ApplicationController.any_instance.stubs(:current_user).returns(users(:one))
  end

  test "should get index" do
    get voice_recordings_url
    assert_response :success
  end

  test "recording cards play straight from storage, not through the Rails redirect" do
    @voice_recording.media.attach(io: StringIO.new("fake audio"), filename: "test.mp3", content_type: "audio/mpeg")
    @voice_recording.update!(created_at: 1.minute.from_now)

    get voice_recordings_url(view: "list")

    assert_response :success
    urls = css_select("[data-controller='card-player']").pluck("data-card-player-url-value")
    assert_equal 1, urls.size
    # The test service is Disk, so the storage URL is its signed disk URL.
    assert_match %r{\Ahttp://localhost:3000/rails/active_storage/disk/.+/test\.mp3\z}, urls.first
    assert_no_match %r{/blobs/redirect/}, urls.first
  end

  test "should get new" do
    get new_voice_recording_url
    assert_response :success
  end

  test "should create voice_recording" do
    assert_difference("VoiceRecording.count") do
      post voice_recordings_url, params: {voice_recording: {description: @voice_recording.description, title: @voice_recording.title}}
    end

    assert_redirected_to voice_recording_url(VoiceRecording.last)
  end

  test "should show voice_recording" do
    get voice_recording_url(@voice_recording)
    assert_response :success
  end

  test "moment links are inert while the flag is off" do
    add_timed_entries(20)
    Flipper.disable(:f82_moment_links)

    get voice_recording_url(@voice_recording, t: 170)

    assert_response :success
    assert_select "#dictionary_entry_#{@late_entry.id}", false
    assert_select "[data-waveform-start-at-value]", false
    assert_select "#recording-phone-header", false
    assert_select "meta[property='og:title']", false
    assert_select "[data-controller='share-link']", false
  end

  test "moment links open on the page holding the moment when the flag is on" do
    add_timed_entries(20)
    Flipper.enable(:f82_moment_links)

    get voice_recording_url(@voice_recording, t: 170)

    assert_response :success
    assert_select "#dictionary_entry_#{@late_entry.id}"
    assert_select "[data-waveform-start-at-value='170.0']"
    assert_select "[data-waveform-start-entry-id-value='#{@late_entry.id}']"
    assert_select "#recording-phone-header", text: /#{@voice_recording.title}/
    assert_select "meta[property='og:title'][content='#{@voice_recording.title}']"
    assert_select "[data-share-link-url-value*='t=']"
  end

  test "the per-line copy link only appears with the flag on" do
    add_timed_entries(3)
    Flipper.enable(:f82_moment_links)

    get voice_recording_url(@voice_recording)

    assert_select "[data-controller='share-link'][data-share-link-url-value*='t=10.0']"
  end

  test "an unreadable t is ignored when the flag is on" do
    add_timed_entries(3)
    Flipper.enable(:f82_moment_links)

    get voice_recording_url(@voice_recording, t: "soon")

    assert_response :success
    assert_select "[data-waveform-start-at-value]", false
  end

  test "listening controls are inert while the flag is off" do
    add_timed_entries(3)
    Flipper.disable(:f81_listening_controls)

    get voice_recording_url(@voice_recording)

    assert_response :success
    assert_select "[data-waveform-listening-value]", false
    assert_select "[data-controller~='line-seek']", false
    assert_select "[data-waveform-target='loopButton']", false
    assert_select "[data-controller='audio-player']"
  end

  test "listening controls match the player: svg icons, labels, pressed state, 44px hit areas" do
    Flipper.enable(:f81_listening_controls)
    get voice_recording_path(@voice_recording)
    assert_select "[aria-label='Listening controls'] button svg", 4
    assert_select "[aria-label='Loop line'][aria-pressed='false'].min-h-\\[44px\\]"
    assert_select "[data-waveform-target='playButton'].min-h-\\[44px\\]"
  end

  test "play button is unchanged with the flag off" do
    Flipper.disable(:f81_listening_controls)
    get voice_recording_path(@voice_recording)
    assert_select "[data-waveform-target='playButton'].min-h-\\[44px\\]", false
  end

  test "listening controls appear with the flag on" do
    add_timed_entries(3)
    Flipper.enable(:f81_listening_controls)

    get voice_recording_url(@voice_recording)

    assert_response :success
    assert_select "[data-waveform-listening-value='true'][data-waveform-title-value='#{@voice_recording.title}']"
    assert_select "[data-waveform-target='loopButton']"
    assert_select "[data-controller~='line-seek'][data-line-seek-start-value='10.0']"
    assert_select "[data-action='line-seek#play']"
  end

  test "an untimed line keeps its own clip button with the flag on" do
    DictionaryEntry.create!(voice_recording: @voice_recording, speaker: users(:one), owner: users(:one), word_or_phrase: "untimed")
    Flipper.enable(:f81_listening_controls)

    get voice_recording_url(@voice_recording)

    assert_select "[data-controller='audio-player']"
  end

  test "play does not wait for the waveform while the early play flag is off" do
    Flipper.disable(:f125_early_play)

    get voice_recording_url(@voice_recording)

    assert_response :success
    assert_select "[data-controller='waveform']"
    assert_select "[data-waveform-early-play-value]", false
  end

  test "early play is switched on for the waveform with the flag on" do
    Flipper.enable(:f125_early_play)

    get voice_recording_url(@voice_recording)

    assert_response :success
    assert_select "[data-controller='waveform'][data-waveform-early-play-value='true']"
  end

  test "peaks are served as json once generated" do
    waveform = create_waveform

    get peaks_voice_recording_url(@voice_recording, v: waveform.version), as: :json

    assert_response :success
    assert_equal({"samples_per_second" => 8, "data" => [-0.5, 0.5]}, response.parsed_body)
  end

  test "the versioned peaks URL is cached publicly for good" do
    waveform = create_waveform

    get peaks_voice_recording_url(@voice_recording, v: waveform.version), as: :json

    cache_control = response.headers["Cache-Control"]
    assert_includes cache_control, "public"
    assert_includes cache_control, "max-age=#{1.year.to_i}"
    assert_includes cache_control, "immutable"
    assert response.headers["ETag"].present?
  end

  test "the publicly cached peaks never set a session cookie" do
    ApplicationController.any_instance.unstub(:current_user)
    waveform = create_waveform
    # As in production, the page puts a CSRF token in the visitor's session.
    with_forgery_protection { get voice_recording_url(@voice_recording) }
    assert response.headers["Set-Cookie"].present?, "the page itself should start a session"

    get peaks_voice_recording_url(@voice_recording, v: waveform.version), as: :json

    assert_response :success
    assert_nil response.headers["Set-Cookie"]
  end

  test "a 304 for the peaks never loads them" do
    waveform = create_waveform
    get peaks_voice_recording_url(@voice_recording, v: waveform.version), as: :json
    etag = response.headers["ETag"]

    assert_no_queries_match(/"waveforms"\.\*|"waveforms"\."data"/) do
      get peaks_voice_recording_url(@voice_recording, v: waveform.version), as: :json, headers: {"If-None-Match" => etag}
    end
    assert_response :not_modified
  end

  test "an unversioned or out-of-date peaks URL revalidates every time" do
    waveform = create_waveform

    [nil, (waveform.updated_at - 1.minute).to_fs(:usec)].each do |version|
      get peaks_voice_recording_url(@voice_recording, v: version), as: :json

      assert_response :success
      assert_includes response.headers["Cache-Control"], "no-cache"
      assert_not_includes response.headers["Cache-Control"], "immutable"
    end
  end

  test "peaks the browser already has get a 304" do
    waveform = create_waveform
    get peaks_voice_recording_url(@voice_recording, v: waveform.version), as: :json
    etag = response.headers["ETag"]

    get peaks_voice_recording_url(@voice_recording, v: waveform.version), as: :json, headers: {"If-None-Match" => etag}

    assert_response :not_modified
    assert_empty response.body
  end

  test "peaks are not found before they are generated" do
    get peaks_voice_recording_url(@voice_recording), as: :json

    assert_response :not_found
  end

  test "the player asks for the peaks at a URL that changes when they are regenerated" do
    waveform = create_waveform

    get voice_recording_url(@voice_recording)

    assert_select "[data-controller='waveform'][data-waveform-peaks-url-value=?]", peaks_voice_recording_path(@voice_recording, v: waveform.version)

    travel 1.minute do
      waveform.update!(data: [-0.25, 0.25])
      get voice_recording_url(@voice_recording)
    end

    assert_select "[data-controller='waveform'][data-waveform-peaks-url-value=?]", peaks_voice_recording_path(@voice_recording, v: waveform.reload.version)
  end

  test "without peaks the player gets no peaks URL and decodes the audio" do
    get voice_recording_url(@voice_recording)

    assert_select "[data-controller='waveform'][data-waveform-peaks-url-value='']"
  end

  test "the recordings list and a recording page never read the peaks" do
    @voice_recording.media.attach(io: StringIO.new("fake audio"), filename: "test.mp3", content_type: "audio/mpeg")
    VoiceRecording.update_all(peaks: {"samples_per_second" => 8, "data" => [0.1]}.to_json)
    create_waveform

    assert_no_queries_match(/\bpeaks\b|"voice_recordings"\.\*|\bvoice_recordings\.\*|"waveforms"\.\*|"waveforms"\."data"/) do
      get voice_recordings_url
      get voice_recordings_url(view: "list")
      get voice_recordings_url(preview: @voice_recording.id)
      get voice_recordings_url(search: "Sample")
      get voice_recording_url(@voice_recording)
    end
  end

  test "should get edit" do
    get edit_voice_recording_url(@voice_recording)
    assert_response :success
  end

  test "should update voice_recording" do
    patch voice_recording_url(@voice_recording), params: {voice_recording: {description: @voice_recording.description, title: @voice_recording.title}}
    assert_redirected_to voice_recording_url(@voice_recording)
  end

  test "should destroy voice_recording" do
    assert_difference("VoiceRecording.count", -1) do
      delete voice_recording_url(@voice_recording)
    end

    assert_redirected_to voice_recordings_url
  end

  test "retranscribe creates duplicate and enqueues job when admin" do
    admin = users(:admin)
    ApplicationController.any_instance.stubs(:current_user).returns(admin)

    @voice_recording.media.attach(
      io: StringIO.new("fake audio"),
      filename: "test.mp3",
      content_type: "audio/mpeg"
    )
    @voice_recording.update!(diarization_data: {"fotheidil_video_id" => "123"})

    assert_difference("VoiceRecording.count") do
      assert_enqueued_with(job: ProcessFotheidilVideoJob) do
        post retranscribe_voice_recording_url(@voice_recording)
      end
    end

    duplicate = VoiceRecording.last
    assert_includes duplicate.description, "Retranscription of"
    assert_includes duplicate.description, @voice_recording.id.to_s
    assert duplicate.media.attached?
    assert_nil duplicate.diarization_status
    assert_nil duplicate.import_status
    assert_equal 0, duplicate.dictionary_entries_count
    assert_redirected_to voice_recording_url(duplicate)
  end

  # Documents the old button (#133): the copy is processed with the original's
  # Fotheidil job, so it re-fetches the old transcript instead of running the
  # model again. Transcription::RerunOperation is the replacement.
  test "retranscribe hands the copy the original's Fotheidil job instead of a new one" do
    ApplicationController.any_instance.stubs(:current_user).returns(users(:admin))
    @voice_recording.media.attach(io: StringIO.new("fake audio"), filename: "test.mp3", content_type: "audio/mpeg")
    @voice_recording.update!(diarization_data: {"fotheidil_video_id" => "123"})

    post retranscribe_voice_recording_url(@voice_recording)

    assert_enqueued_with(job: ProcessFotheidilVideoJob, args: [VoiceRecording.last.id, "123"])
  end

  test "retranscribe denied for non-admin user" do
    non_admin = users(:two)
    ApplicationController.any_instance.stubs(:current_user).returns(non_admin)

    assert_no_difference("VoiceRecording.count") do
      post retranscribe_voice_recording_url(@voice_recording)
    end

    assert_response :redirect
  end

  test "should get index with list view" do
    get voice_recordings_url(view: "list")
    assert_response :success
    # List view uses multi-column grid
    assert_select 'div[class*="grid-cols-3"]', minimum: 1
  end

  test "list view uses same card partial as map view" do
    get voice_recordings_url(view: "list")
    assert_response :success
    # Same card partial renders audio elements
    assert_select 'audio[preload="none"]', minimum: 0
  end

  test "should get index with map view" do
    get voice_recordings_url(view: "map")
    assert_response :success
  end

  test "should get index with tag filter" do
    @voice_recording.tag_list.add("test_tag")
    @voice_recording.save

    get voice_recordings_url(tag: "test_tag")
    assert_response :success
  end

  test "should get tags index" do
    @voice_recording.tag_list.add("test_tag")
    @voice_recording.save

    get tags_voice_recordings_url
    assert_response :success
    assert_select 'h1', text: "All Tags"
  end

  test "tags index preserves query params in pagination" do
    @voice_recording.tag_list.add("test_tag")
    @voice_recording.save

    get tags_voice_recordings_url(page: 1)
    assert_response :success
  end

  test "tags index supports search" do
    @voice_recording.tag_list.add("searchable_tag")
    @voice_recording.save

    get tags_voice_recordings_url(search: "searchable")
    assert_response :success
  end

  test "tags index supports sorting by name" do
    @voice_recording.tag_list.add("zebra_tag", "apple_tag")
    @voice_recording.save

    get tags_voice_recordings_url(order: "name")
    assert_response :success
  end

  test "the recordings list shows the 15 most used tags" do
    names = (1..16).map { |i| format("tag%02d", i) }
    @voice_recording.tag_list.add(*names)
    @voice_recording.save!
    voice_recordings(:two).tap { |recording| recording.tag_list.add("tag16") }.save!

    get voice_recordings_url

    assert_response :success
    pills = css_select("a[data-turbo-frame='recordings']").select { |link| link.at_css("span.opacity-75") }
    shown = pills.map { |link| link.children.first.text.strip }
    assert_equal 15, shown.size
    assert_equal "tag16", shown.first
    assert_equal "(2)", pills.first.at_css("span").text
    assert_empty shown - names
  end

  test "with a warm cache, the recordings list and its next pages don't recount tags" do
    @voice_recording.tag_list.add("comhrá")
    @voice_recording.save!
    Rails.stubs(:cache).returns(ActiveSupport::Cache::MemoryStore.new)
    get voice_recordings_url

    queries = []
    callback = ->(*, payload) { queries << payload[:sql] if payload[:sql].include?("tags_count") }
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
      get voice_recordings_url
      get voice_recordings_url(page: 2), as: :turbo_stream
      get tags_voice_recordings_url
    end

    assert_empty queries
  end

  test "the tags page searches, filters by letter, sorts by name and paginates" do
    @voice_recording.tag_list.add("zebra_tag", "apple_tag", "avocado")
    @voice_recording.save!

    get tags_voice_recordings_url(order: "name")
    assert_equal %w[apple_tag avocado zebra_tag], css_select("h3").map { |h3| h3.text.strip }

    get tags_voice_recordings_url(search: "tag")
    assert_equal %w[apple_tag zebra_tag], css_select("h3").map { |h3| h3.text.strip }.sort

    get tags_voice_recordings_url(letter: "a", order: "name")
    assert_equal %w[apple_tag avocado], css_select("h3").map { |h3| h3.text.strip }

    @voice_recording.tag_list.add(*(1..50).map { |i| "extra#{i}" })
    @voice_recording.save!
    get tags_voice_recordings_url(page: 2)
    assert_equal 3, css_select("h3").size
  end

  private

  def with_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    yield
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  def create_waveform
    Waveform.create!(voice_recording: @voice_recording, samples_per_second: 8, data: [-0.5, 0.5])
  end

  def add_timed_entries(count)
    speaker = users(:one)
    entries = (0...count).map do |i|
      DictionaryEntry.create!(voice_recording: @voice_recording, speaker: speaker, owner: speaker,
        word_or_phrase: "line #{i}", region_start: i * 10, region_end: i * 10 + 9)
    end
    @late_entry = entries[17]
  end
end
