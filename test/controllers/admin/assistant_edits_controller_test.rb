require "test_helper"

class Admin::AssistantEditsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:admin)
    ApplicationController.any_instance.stubs(:current_user).returns(@admin)
    ApplicationController.any_instance.stubs(:admin_user?).returns(true)
    ApplicationController.any_instance.stubs(:ensure_admin).returns(true)
    @entry = line(voice_recordings(:one), "Bhí sé ag cur", "It was putting")
    @other = line(voice_recordings(:two), "Tá sé fuar", "It is cold")
  end

  def line(recording, text, translation)
    DictionaryEntry.create!(voice_recording: recording, owner: users(:one), speaker: users(:temporary),
      word_or_phrase: text, translation: translation, region_start: 1, region_end: 2, added_in_review: true)
  end

  def edit(entry, text, via: "mcp")
    PaperTrail.request(whodunnit: @admin.id.to_s, controller_info: {via: via}) { entry.update!(word_or_phrase: text) }
    entry.versions.reorder(:id).last
  end

  test "lists the assistant's changes with the Irish before and after, and nothing else" do
    version = edit(@entry, "Bhí sé ag cur báistí")
    @other.update!(word_or_phrase: "Tá sé an-fhuar") # a person's edit, not the assistant's

    get admin_assistant_edits_url

    assert_response :success
    assert_select "[data-testid=assistant-edit]", 1
    assert_select "##{dom_id(version)} [data-testid=before]", "Bhí sé ag cur"
    assert_select "##{dom_id(version)} [data-testid=after]", "Bhí sé ag cur báistí"
    assert_select "##{dom_id(version)} [data-testid=translation-stale]"
    assert_select "##{dom_id(version)} form[action='#{reify_path(version_id: version.id)}']"
  end

  test "shows the notes on each changed line" do
    version = edit(@entry, "Bhí sé ag cur báistí")
    @entry.entry_notes.create!(user: @admin, body: "Speaker drops the final vowel", via: "mcp")

    get admin_assistant_edits_url

    assert_select "##{dom_id(version)} [data-testid=entry-notes]", /Speaker drops the final vowel/
    assert_select "##{dom_id(version)} [data-testid=entry-notes]", /via the assistant/
  end

  test "filters by recording, day and kind" do
    applied = edit(@entry, "Bhí sé ag cur báistí")
    accepted = edit(@other, "Tá sé an-fhuar", via: "mcp_suggestion")
    accepted.update_columns(created_at: 2.days.ago)

    get admin_assistant_edits_url(recording: voice_recordings(:one).id)
    assert_select "[data-testid=assistant-edit]", 1
    assert_select "##{dom_id(applied)}"

    get admin_assistant_edits_url(on: 2.days.ago.to_date.iso8601)
    assert_select "[data-testid=assistant-edit]", 1
    assert_select "##{dom_id(accepted)}", /Suggestion used by/

    get admin_assistant_edits_url(kind: "applied")
    assert_select "[data-testid=assistant-edit]", 1
    assert_select "##{dom_id(applied)}"
  end

  test "a line changed since says what it reads now and offers no undo" do
    version = edit(@entry, "Bhí sé ag cur báistí")
    @entry.update!(word_or_phrase: "Bhí sé ag cur báistí go trom", translation: "It was raining hard")

    get admin_assistant_edits_url

    assert_select "##{dom_id(version)} [data-testid=after]", "Bhí sé ag cur báistí"
    assert_select "##{dom_id(version)} [data-testid=changed-since]", /go trom/
    assert_select "##{dom_id(version)} [data-testid=translation-stale]", count: 0
    assert_select "##{dom_id(version)} form", count: 0
  end

  test "undo puts back the Irish from before the change" do
    version = edit(@entry, "Bhí sé ag cur báistí")

    post reify_url(version_id: version.id)

    assert_equal "Bhí sé ag cur", @entry.reload.word_or_phrase
  end

  test "plays a line with the lines around it, from the whole recording" do
    version = edit(@entry, "Bhí sé ag cur báistí")
    recording = voice_recordings(:one)
    recording.media.attach(io: StringIO.new("fake audio"), filename: "test.mp3", content_type: "audio/mpeg")
    line(recording, "roimhe", "before").update!(region_start: 0, region_end: 1)
    line(recording, "ina dhiaidh", "after").update!(region_start: 2, region_end: 4)

    get admin_assistant_edits_url

    assert_select "##{dom_id(version)} [data-testid=play-context][data-audio-player-start-value='0.0'][data-audio-player-end-value='4.0']"
  end

  def suggest(entry, text)
    Transcription::SuggestCorrection.new(entry, by: @admin, text:).tap(&:call).candidate
  end

  test "the waiting tab lists the suggestions not yet used, each linked to its review" do
    waiting = suggest(@entry, "Bhí sé ag cur báistí")
    suggest(@other, "Tá sé an-fhuar").dismiss(by: @admin)

    get admin_assistant_edits_url(kind: "waiting")

    assert_select "[data-testid=edits-count]", "1 suggestion waiting for review"
    assert_select "[data-testid=assistant-suggestion]", 1
    assert_select "##{dom_id(waiting)} [data-testid=before]", "Bhí sé ag cur"
    assert_select "##{dom_id(waiting)} [data-testid=after]", "Bhí sé ag cur báistí"
    assert_select "##{dom_id(waiting)} a[href=?]", transcription_run_path(waiting.transcription_run, anchor: dom_id(waiting)), text: "Open review page"
  end

  test "waiting suggestions are not changes, and the other tabs don't list them" do
    suggest(@entry, "Bhí sé ag cur báistí")

    get admin_assistant_edits_url

    assert_select "[data-testid=assistant-suggestion]", 0
    assert_select "[data-testid=edits-count]", "0 changes"
    assert_select "a[href=?]", admin_assistant_edits_path(kind: "waiting"), text: "Waiting for review"
  end

  test "the waiting tab filters by recording, which lists recordings with only suggestions" do
    suggest(@entry, "Bhí sé ag cur báistí")
    other = suggest(@other, "Tá sé an-fhuar")

    get admin_assistant_edits_url(kind: "waiting", recording: voice_recordings(:two).id)

    assert_select "[data-testid=assistant-suggestion]", 1
    assert_select "##{dom_id(other)}"
    assert_select "select[name=recording] option[value='#{voice_recordings(:one).id}']"
  end

  test "is listed in the admin menu" do
    get admin_assistant_edits_url
    assert_select "a[href='#{admin_assistant_edits_path}']", "Assistant suggestions"
  end

  test "is for admins only" do
    ApplicationController.any_instance.unstub(:ensure_admin)

    get admin_assistant_edits_url

    assert_redirected_to root_path
  end

  private

  def dom_id(record)
    ActionView::RecordIdentifier.dom_id(record)
  end
end
