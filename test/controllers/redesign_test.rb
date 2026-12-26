require "test_helper"

# The 2026 redesign (flag redesign): the home page, the recording page with
# read along and focus, and check mode in the new look. With the flag off
# every page is as it was (the existing tests cover that). The admin inbox
# ships without a flag: see Admin::InboxTest below.
class RedesignTest < ActionDispatch::IntegrationTest
  setup do
    Flipper.enable(:redesign)
    @recording = voice_recordings(:one)
    @recording.dictionary_entries.destroy_all
    @lines = [1, 2, 3].map do |n|
      DictionaryEntry.create!(voice_recording: @recording, speaker: users(:speaker), owner: users(:one),
        word_or_phrase: "líne #{n}", translation: "line #{n}", region_start: n, region_end: n + 1)
    end
  end

  test "flag off: the old home page and navigation" do
    Flipper.disable(:redesign)
    get home_path

    assert_select "body.rd", false
    assert_select "[data-testid=home-redesign]", false
    assert_select "h2", text: "The Irish of Mayo"
  end

  test "home: the headline, a search box, the four dialect areas and the 1926 map" do
    get home_path

    assert_response :success
    assert_select "body.rd"
    assert_select "[data-testid=home-redesign]"
    assert_select "h1", text: "Mayo Irish, in its speakers' own voices."
    assert_select "form[action=?][method=get] input[name=search]", voice_recordings_path
    assert_select "a[href=?]", voice_recordings_path(dialect: "acaill")
    assert_select "a[href=?]", voice_recordings_path(dialect: "tuaisceart_mhaigh_eo")
    assert_select "a[href=?]", "/1926"
    assert_select "a[href=?]", "https://github.com/seocahill/abairt/releases/latest/download/abairt-listen.apk"
  end

  test "home: still sticks to the collection, no course or learning tools" do
    get home_path

    assert_no_match(/Mayo Irish course|word ?lists?|Anki|spaced repetition/i, response.body)
  end

  test "home: the new navigation names the ways in, and a way back" do
    get home_path

    assert_select "nav[aria-label=Main]" do
      %w[Listen Words Speakers Translators].each { |label| assert_select "a", text: label }
      assert_select "a", text: "Map", count: 0
      assert_select "form[action=?] button", classic_look_path, text: "Old Abairt"
    end
  end

  test "Old Abairt: a browser can go back to the old look, and come back" do
    post classic_look_path
    assert_redirected_to home_path

    get home_path
    assert_select "body.rd", false
    assert_select "[data-testid=home-redesign]", false
    assert_select "form[action=?] input[name=_method][value=delete]", classic_look_path
    assert_select "form[action=?] button", classic_look_path, text: "New Abairt"

    delete classic_look_path
    get home_path
    assert_select "body.rd"
  end

  test "Old Abairt: no switch to offer when the redesign is off" do
    Flipper.disable(:redesign)
    get home_path

    assert_select "form[action=?]", classic_look_path, false
  end

  test "home: thanks the translators, most lines first" do
    @lines.first(2).each { |line| line.update!(translator: users(:one)) }
    @lines.last.update!(translator: users(:two))
    get home_path

    assert_select "[data-testid=home-translators]" do
      assert_select "ol li", minimum: 2
      assert_select "ol li a[href=?]", translator_leaderboard_path(users(:one)), text: /lines? translated/
      assert_select "a[href=?]", translator_leaderboard_index_path
    end
  end

  test "home: no story card when nothing can be played yet" do
    NowPlaying.stubs(:pick).returns(nil)
    get home_path

    assert_select "[data-testid=now-playing]", false
  end

  test "home: the story card shows a line and opens the recording there" do
    NowPlaying.stubs(:pick).returns(NowPlaying::Pick.new(recording: @recording, line: @lines[1]))
    get home_path

    assert_select "[data-testid=now-playing]" do
      assert_select "p[lang=ga]", text: "líne 2"
      assert_select "p[lang=en]", text: "line 2"
      assert_select "a[href=?]", voice_recording_path(@recording, t: 2.0)
    end
  end

  test "about: what Abairt is, the two videos, the dialects and the questions" do
    get about_path

    assert_response :success
    assert_select "h1", text: /An chéad chainteoir eile/
    assert_select "video source[src*=?]", "Monolingual Irish Speaker.mp4"
    assert_select "video source[src*=?]", "darren-reagan-bofield.mp4"
    assert_select "#mayo-heading", text: "The Irish of Mayo"
    assert_select "#faq + div details summary", text: /Is Abairt free\?/
    assert_select "details", 6
  end

  test "about: in the nav and the footer" do
    get home_path

    assert_select "nav a[href=?]", about_path, text: "About"
    assert_select "footer a[href=?]", about_path
  end

  test "about: the old look keeps it all on the home page" do
    Flipper.disable(:redesign)

    get about_path

    assert_redirected_to home_path(anchor: "faq")
  end

  test "recording: read along, with a Focus switch and the lines" do
    get voice_recording_path(@recording)

    assert_response :success
    assert_select "#recording-layout[data-controller~=rd-mode]"
    assert_select "button[data-action='rd-mode#focus'][aria-pressed=false]", text: "Focus"
    assert_select "button[data-action='rd-mode#read'][aria-pressed=true]", text: "Read along"
    assert_select ".rd-transcript #entries-container > [id^=dictionary_entry_]", 3
    assert_select "[data-testid=transcript-progress]", text: /checked 0 of 3 lines/
  end

  test "recording: the player is the same waveform controller" do
    get voice_recording_path(@recording)

    assert_select ".rd-player [data-controller~=waveform]"
  end

  test "recording: a video docks with the player, so the picture and controls stay in view" do
    @recording.media.attach(io: StringIO.new("not really a video"), filename: "clip.mp4", content_type: "video/mp4")

    get voice_recording_path(@recording)

    assert_select ".rd-player", 1
    assert_select ".rd-player.sticky .waveform-video video"
    assert_select ".rd-player.sticky [data-waveform-target=playButton]"
  end

  test "recording: Help check only with check mode on" do
    sign_in_stub(users(:admin))
    get voice_recording_path(@recording)
    assert_select "a[href=?]", voice_recording_check_path(@recording), false

    Flipper.enable(:f140_check_mode)
    get voice_recording_path(@recording)
    assert_select "a[href=?]", voice_recording_check_path(@recording), text: "Help check this recording"
  end

  test "check mode: the line, the same form and shortcuts, and the lines around it" do
    sign_in_stub(users(:one))
    Flipper.enable(:f140_check_mode)
    get voice_recording_check_path(@recording, entry_id: @lines[1].id)

    assert_response :success
    assert_select "[data-testid=check-count]", "3 of 3 left"
    assert_select "[data-controller=check] textarea[name='dictionary_entry[word_or_phrase]']", text: /líne 2/
    assert_select "input[type=submit][value='Confirm and next']"
    assert_select "nav[aria-label='Lines around this one'] li", 3
    assert_select "nav[aria-label='Lines around this one'] [aria-current=true]", text: /líne 2/
    assert_select "nav[aria-label='Lines around this one'] a[href=?]", voice_recording_check_path(@recording, entry_id: @lines[0].id)
  end

  test "check mode: says so when every line is checked" do
    sign_in_stub(users(:one))
    Flipper.enable(:f140_check_mode)
    @lines.each { |line| line.update!(accuracy_status: :confirmed) }
    get voice_recording_check_path(@recording)

    assert_select "p", /Every line in this recording has been checked/
  end

  test "listen: the recordings page in the new look, dialect areas as chips" do
    get voice_recordings_path(dialect: "acaill")

    assert_response :success
    assert_select "h1", "Listen"
    assert_select "nav[aria-label='Dialect areas'] a[aria-current=true]", "Acaill"
    assert_select "nav[aria-label='Dialect areas'] a", text: "All of Mayo"
    assert_select "form[role=search] input[name=search]"
    assert_select "#recordings-container"
    assert_select "[data-controller~=map] #map"
  end

  test "listen: list view drops the map" do
    get voice_recordings_path(view: "list")

    assert_select "#map", false
    assert_select "[role=group][aria-label='Show as'] a[aria-current=true]", "List"
  end

  test "words: search every word and phrase, each with who said it and where" do
    get dictionary_entries_path(show_all: "1")

    assert_response :success
    assert_select "h1", "Words"
    assert_select "form[role=search] input[name=search]"
    assert_select "input[type=checkbox][name=media]"
    assert_select "#entries-container > [id^=dictionary_entry_]", minimum: 1
    assert_select "#entries-container p.font-display", minimum: 1
  end

  test "speakers: the people in the collection, with the map" do
    get users_path

    assert_response :success
    assert_select "h1", "Speakers"
    assert_select "nav[aria-label='Dialect areas'] a[aria-current=true]", "All of Mayo"
    assert_select "#users-container"
    assert_select "[data-controller~=map] #map"
  end

  test "speaker profile: who they are, their recordings and their lines" do
    speaker = users(:speaker)
    get user_path(speaker)

    assert_response :success
    assert_select "h1#profile_name", speaker.name
    assert_select "#lines-heading", "Lines"
    assert_select "#entries-container > [id^=dictionary_entry_]", minimum: 1
  end

  test "word page: the line, who said it, and its versions" do
    line = @lines.first
    line.update!(word_or_phrase: "líne a haon")
    get dictionary_entry_path(line)

    assert_response :success
    assert_select "h1", "líne a haon"
    assert_select "#versions-heading", "Versions"
    assert_select "a[href=?]", voice_recording_path(@recording, t: 1.0)
  end

  test "topics: every topic, by letter or search" do
    get tags_voice_recordings_path

    assert_response :success
    assert_select "h1", "Topics"
    assert_select "nav[aria-label='By first letter'] a[aria-current=true]", "All"
  end

  test "translators and a translator's lines" do
    @lines.first.update!(translator: users(:one))
    get translator_leaderboard_index_path
    assert_select "h1", "Translators"
    assert_select "a[href=?]", translator_leaderboard_path(users(:one))

    get translator_leaderboard_path(users(:one))
    assert_select "h1", users(:one).name
    assert_select "#entries-container > [id^=dictionary_entry_]", minimum: 1
  end

  test "sign in and sign up in the new look, with the same fields" do
    get login_path
    assert_select "body.rd"
    assert_select "h1", "Sign in"
    assert_select "form[action=?] input#password-email[name=email]", login_path
    assert_select "form[action=?] input#email-address[name=email]", login_requests_path
    assert_select "input#token[name=token]"

    get new_registration_path
    assert_select "h1", "Cláraigh / Sign up"
    assert_select "form#claraigh input[name=?][required]", "user[name]"
    assert_select "input[name=?]", "bot-field"
  end

  private

  def sign_in_stub(user)
    ApplicationController.any_instance.stubs(:current_user).returns(user)
  end
end

module Admin
  class InboxTest < ActionDispatch::IntegrationTest
    setup do
      @admin = users(:admin)
      ApplicationController.any_instance.stubs(:current_user).returns(@admin)
      ApplicationController.any_instance.stubs(:admin_user?).returns(true)
      ApplicationController.any_instance.stubs(:ensure_admin).returns(true)
    end

    test "the admin home opens on what is waiting, then every admin page" do
      get admin_root_path

      assert_response :success
      assert_select "h1", text: "Inbox"
      assert_select "[data-testid=inbox-item]", 4
      assert_select "[data-testid=inbox-item][href=?]", admin_assistant_edits_path(kind: "waiting")
      assert_select "[data-testid=inbox-item][href=?]", admin_transcription_runs_path(status: "ready")
      assert_select "[data-testid=inbox-item][href=?]", admin_users_path(kind: "members", pending: true)
      assert_select "[data-testid=inbox-item][href=?]", admin_recordings_path(show: "processing")
      assert_select "[data-testid=inbox-suggestion]", false
      assert_select "[data-testid=inbox-empty]", text: /Nothing waiting on you/
      assert_select "[data-testid=inbox-checking] a[href=?]", admin_recordings_path
    end

    test "processing problems: how many recordings abair.ie couldn't finish, greyed at none (#295)" do
      get admin_root_path
      assert_select "[data-testid=inbox-item].text-ink-3[href=?]", admin_recordings_path(show: "processing"), text: /Processing problems\s*0/

      voice_recordings(:one).transcription_failed!("Abair API 503: Service Unavailable")
      get admin_root_path
      assert_select "[data-testid=inbox-item].text-moss-deep[href=?]", admin_recordings_path(show: "processing"), text: /Processing problems\s*1/
    end

    test "the oldest waiting suggestion can be used or kept from the inbox" do
      entry = DictionaryEntry.create!(voice_recording: voice_recordings(:one), owner: users(:one), speaker: users(:temporary),
        word_or_phrase: "Bhí sé ag cur", translation: "It was putting", region_start: 1, region_end: 2, added_in_review: true)
      candidate = Transcription::SuggestCorrection.new(entry, by: @admin, text: "Bhí sé ag cur báistí").tap(&:call).candidate

      get admin_root_path

      assert_select "[data-testid=inbox-suggestion]" do
        assert_select "[data-testid=before]", "Bhí sé ag cur"
        assert_select "[data-testid=after]", "Bhí sé ag cur báistí"
        assert_select "form[action=?] button[type=submit]", admin_assistant_suggestion_path(candidate), text: /Use suggestion/
        assert_select "form[action=?] textarea[name='transcription_candidate[review_note]']", admin_assistant_suggestion_path(candidate)
        assert_select "form[action=?] input[type=submit][value='Keep current']", admin_assistant_suggestion_path(candidate)
        assert_select "a[href=?]", admin_root_path(after: candidate.id), text: "Skip"
      end

      get admin_root_path(after: candidate.id)
      assert_select "[data-testid=inbox-suggestion]", false
    end

    test "sign-ups can be let in from the inbox" do
      pending = User.create!(name: "Nua", email: "nua@example.com", role: :student, confirmed: false)
      get admin_root_path

      assert_select "[data-testid=inbox-signups]" do
        assert_select "form[action=?] button", approve_admin_user_path(pending), text: "Approve"
        assert_select "form[action=?] button", reject_admin_user_path(pending), text: "Reject"
      end
    end

    test "the inbox badge counts what is waiting" do
      User.create!(name: "Nua", email: "nua@example.com", role: :student, confirmed: false)
      get admin_root_path

      assert_select "nav[aria-label=Admin] [aria-label$=waiting]"
    end
  end
end
