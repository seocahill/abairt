require "test_helper"

class Admin::AssistantSuggestionsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:admin)
    ApplicationController.any_instance.stubs(:current_user).returns(@admin)
    ApplicationController.any_instance.stubs(:ensure_admin).returns(true)
    @entry = DictionaryEntry.create!(voice_recording: voice_recordings(:one), owner: users(:one), speaker: users(:temporary),
      word_or_phrase: "Bhí sé ag cur", translation: "It was putting", region_start: 1, region_end: 2, added_in_review: true)
    @suggestion = Transcription::SuggestCorrection.new(@entry, by: @admin, text: "Bhí sé ag cur báistí").tap(&:call).candidate
  end

  def decide(status, **extra)
    patch admin_assistant_suggestion_url(@suggestion), params: {transcription_candidate: {status:, **extra}}, as: :turbo_stream
  end

  test "the waiting tab offers use, and keep current with a reason, on each suggestion" do
    get admin_assistant_edits_url(kind: "waiting")

    row = "##{dom_id(@suggestion)}"
    assert_select "#{row} form[action='#{admin_assistant_suggestion_path(@suggestion)}'] button[type=submit]", "Use suggestion"
    assert_select "#{row} form textarea[name='transcription_candidate[review_note]']"
    assert_select "#{row} form input[type=submit][value='Keep current']"
  end

  test "using a suggestion changes the line as the assistant's suggestion, and the row says so" do
    decide("accepted", current_text: "Bhí sé ag cur")

    assert_response :success
    assert_equal "Bhí sé ag cur báistí", @entry.reload.word_or_phrase
    assert_equal "mcp_suggestion", @entry.versions.reorder(:id).last.via
    assert_select "turbo-stream[action=replace][target='#{dom_id(@suggestion)}'] [data-testid=resolution]", "Used"
  end

  test "keeping the current line keeps the reason on the suggestion for the assistant" do
    decide("dismissed", review_note: "  He says 'ag cur' here: listen at the end.  ")

    assert_response :success
    assert_equal "Bhí sé ag cur", @entry.reload.word_or_phrase
    assert_equal ["dismissed", "He says 'ag cur' here: listen at the end.", @admin], @suggestion.reload.values_at(:status, :review_note, :resolved_by)
    assert_select "turbo-stream [data-testid=resolution]", "Kept current"
    assert_select "turbo-stream [data-testid=review-note]", /listen at the end/
  end

  test "a line changed since it was seen is not overwritten, and the row says why" do
    @entry.update!(word_or_phrase: "Bhí sé ag cur go trom")

    decide("accepted", current_text: "Bhí sé ag cur")

    assert_response :unprocessable_content
    assert_equal "Bhí sé ag cur go trom", @entry.reload.word_or_phrase
    assert @suggestion.reload.pending?
    assert_select "turbo-stream [role=alert]"
  end

  test "a confirmed line offers no use button" do
    @entry.update_columns(accuracy_status: DictionaryEntry.accuracy_statuses[:confirmed])

    get admin_assistant_edits_url(kind: "waiting")

    assert_select "##{dom_id(@suggestion)} button", text: "Use suggestion", count: 0
    assert_select "##{dom_id(@suggestion)}", /deconfirm/
  end

  test "is for admins only" do
    ApplicationController.any_instance.unstub(:ensure_admin)

    decide("dismissed")

    assert @suggestion.reload.pending?
  end

  private

  def dom_id(record)
    ActionView::RecordIdentifier.dom_id(record)
  end
end
