require "test_helper"

# Flag f259_line_editing: edit a line with a keyboard or on a phone, on the
# recording page and the dictionary page (#259).
class LineEditingTest < ActionDispatch::IntegrationTest
  INLINE_EDIT_JS = Rails.root.join("app/javascript/controllers/inline_edit_controller.js")

  setup do
    @editor = users(:one)
    @recording = voice_recordings(:one)
    @line = DictionaryEntry.create!(voice_recording: @recording, speaker: @editor, owner: @editor,
      word_or_phrase: "test line alpha", translation: "first test line", region_start: 1.0, region_end: 2.0)
    @untranslated = DictionaryEntry.create!(voice_recording: @recording, speaker: @editor, owner: @editor,
      word_or_phrase: "test line beta", translation: "", region_start: 3.0, region_end: 4.0)
    @confirmed = DictionaryEntry.create!(voice_recording: @recording, speaker: @editor, owner: @editor,
      word_or_phrase: "test line gamma", translation: "third test line", region_start: 5.0, region_end: 6.0,
      accuracy_status: :confirmed)
    @word = DictionaryEntry.create!(speaker: @editor, owner: @editor, word_or_phrase: "test word delta", translation: "", quality: :good)
    DictionaryEntry.any_instance.stubs(:create_audio_snippet).returns(true)
  end

  teardown do
    Flipper.disable(:f259_line_editing)
    Flipper.disable(:f81_listening_controls)
  end

  test "flag off: recording lines keep the hover pencil, placeholders and no labels" do
    sign_in
    get voice_recording_url(@recording)
    assert_response :success
    assert_select "button[aria-label='Edit this line']", false
    assert_select "#dictionary_entry_#{@line.id} button[title='Edit'].opacity-0"
    assert_select "#dictionary_entry_#{@line.id} textarea[placeholder='Word or phrase']"
    assert_select "#dictionary_entry_#{@line.id} label", false
    assert_select "#dictionary_entry_#{@line.id} [data-inline-edit-target='errors']", false
    assert_select "[data-action*='keydown.esc']", false
  end

  test "flag off: the dictionary page renders as before" do
    sign_in
    get dictionary_entries_url(search: "delta")
    assert_response :success
    assert_select "#dictionary_entry_#{@word.id} [data-action='click->inline-edit#showForm']", 2
    assert_select "button[aria-label^='Edit']", false
  end

  test "flag on: each editable recording line has a named pencil that controls its form" do
    sign_in
    Flipper.enable(:f259_line_editing)
    get voice_recording_url(@recording)
    assert_response :success

    [@line, @untranslated].each do |entry|
      assert_select "#dictionary_entry_#{entry.id}[data-inline-edit-focus-key-value='dictionary_entry_#{entry.id}']"
      assert_select "#dictionary_entry_#{entry.id} button[aria-label='Edit this line'][aria-expanded='false']" \
        "[aria-controls='dictionary_entry_#{entry.id}_form'][data-inline-edit-target='button']", 1
      assert_select "#dictionary_entry_#{entry.id}_form[data-action='keydown.esc->inline-edit#cancel']", 1
      assert_select "#dictionary_entry_#{entry.id} button[title='Edit']", false
    end
    assert_select "#dictionary_entry_#{@line.id} button[aria-label='Edit this line'].min-w-\\[44px\\].min-h-\\[44px\\]"
  end

  test "flag on: the edit form labels Irish, English and Speaker with unique ids per line" do
    sign_in
    Flipper.enable(:f259_line_editing)
    get voice_recording_url(@recording)

    ids = []
    [@line, @untranslated].each do |entry|
      form = css_select("#dictionary_entry_#{entry.id}_form").first
      irish = form.at_css("textarea[lang='ga']")
      english = form.at_css("textarea[lang='en']")
      speaker = form.at_css("select")
      assert_equal "Irish", form.at_css("label[for='#{irish["id"]}']").text
      assert_equal "English", form.at_css("label[for='#{english["id"]}']").text
      assert_equal "Speaker", form.at_css("label[for='#{speaker["id"]}']").text
      assert_nil irish["placeholder"]
      assert_nil english["placeholder"]
      assert_includes form.text, "Esc cancels"
      assert form.at_css("[data-inline-edit-target='errors'][role='alert']")
      ids.concat([irish["id"], english["id"], speaker["id"]])
    end
    assert_equal ids.uniq, ids
  end

  test "flag on: confirmed lines and signed-out visitors get no pencil" do
    Flipper.enable(:f259_line_editing)
    sign_in
    get voice_recording_url(@recording)
    assert_select "#dictionary_entry_#{@confirmed.id} button[aria-label='Edit this line']", false
    assert_select "#dictionary_entry_#{@confirmed.id}", text: /Confirmed - cannot edit/

    sign_out
    get voice_recording_url(@recording)
    assert_response :success
    assert_select "button[aria-label='Edit this line']", false
  end

  test "flag on: every line's play button is named Play this line, with listening controls on and off" do
    Flipper.enable(:f259_line_editing)
    sign_in
    [false, true].each do |listening|
      listening ? Flipper.enable(:f81_listening_controls) : Flipper.disable(:f81_listening_controls)
      get voice_recording_url(@recording)
      [@line, @untranslated, @confirmed].each do |entry|
        assert_select "#dictionary_entry_#{entry.id} button[aria-label='Play this line']", 1, "f81 #{listening}"
      end
    end
  end

  test "flag on: dictionary words get named pencils and only reference controller actions that exist" do
    Flipper.enable(:f259_line_editing)
    sign_in
    get dictionary_entries_url(search: "delta")
    assert_response :success

    key = "dictionary_entry_#{@word.id}"
    assert_select "##{key} button[aria-label='Edit Irish'][aria-controls='#{key}_word_or_phrase_form']", 1
    assert_select "##{key} button[aria-label='Edit English'][aria-controls='#{key}_translation_form']", 1
    assert_select "##{key} input[lang='ga'][id='#{key}_word_or_phrase_dictionary_entry_word_or_phrase']"
    assert_select "##{key} label[for='#{key}_word_or_phrase_dictionary_entry_word_or_phrase']", text: "Irish"
    assert_select "##{key} label[for='#{key}_translation_dictionary_entry_translation']", text: "English"
    assert_select "##{key}", text: /Add translation/

    actions = css_select("[data-action*='inline-edit#']").flat_map { |el| el["data-action"].scan(/inline-edit#(\w+)/).flatten }.uniq
    assert_includes actions, "edit"
    actions.each { |action| assert_match(/^  #{action}\(/, File.read(INLINE_EDIT_JS), "inline_edit_controller.js has no #{action}()") }
  end

  test "the recording page's line actions all exist in the controller" do
    Flipper.enable(:f259_line_editing)
    sign_in
    get voice_recording_url(@recording)
    actions = css_select("[data-action*='inline-edit#']").flat_map { |el| el["data-action"].scan(/inline-edit#(\w+)/).flatten }.uniq
    assert_equal %w[cancel edit submitEnd], actions.sort
    actions.each { |action| assert_match(/^  #{action}\(/, File.read(INLINE_EDIT_JS)) }
  end

  test "saving a dictionary word replaces its card" do
    Flipper.enable(:f259_line_editing)
    sign_in
    patch dictionary_entry_url(@word), params: {dictionary_entry: {translation: "a test word"}}, as: :turbo_stream
    assert_response :success
    assert_equal "a test word", @word.reload.translation
    assert_select "turbo-stream[action='replace'][target='dictionary_entry_#{@word.id}']"
  end

  test "a failed dictionary save keeps the form and says why" do
    Flipper.enable(:f259_line_editing)
    sign_in
    DictionaryEntry.create!(speaker: @editor, owner: @editor, word_or_phrase: "test word epsilon")
    patch dictionary_entry_url(@word), params: {inline_edit: 1, dictionary_entry: {word_or_phrase: "test word epsilon"}}, as: :turbo_stream
    assert_response :unprocessable_entity
    assert_select "turbo-stream[action='update'][targets=\"#dictionary_entry_#{@word.id} [data-inline-edit-target='errors']\"]"
    assert_includes response.body, "already been taken"
    assert_equal "test word delta", @word.reload.word_or_phrase
  end

  test "a failed save from the standalone edit page still re-renders it with its errors" do
    sign_in
    DictionaryEntry.create!(speaker: @editor, owner: @editor, word_or_phrase: "test word epsilon")
    patch dictionary_entry_url(@word), params: {dictionary_entry: {word_or_phrase: "test word epsilon"}},
      headers: {"Accept" => "text/vnd.turbo-stream.html, text/html, application/xhtml+xml"}
    assert_response :unprocessable_entity
    assert_equal "text/html", response.media_type
    assert_includes response.body, "already been taken"
  end

  test "flag on: lines the user can't edit carry no hidden edit form" do
    Flipper.enable(:f259_line_editing)
    sign_in
    get voice_recording_url(@recording)
    assert_select "#dictionary_entry_#{@confirmed.id} form textarea", false
    sign_out
    get voice_recording_url(@recording)
    assert_select "[data-inline-edit-target='form'] textarea", false
  end

  test "a failed recording line save answers with its errors, not a missing template" do
    sign_in
    DictionaryEntry.any_instance.stubs(:update).returns(false)
    patch voice_recording_dictionary_entry_url(@recording, @line), params: {dictionary_entry: {translation: "changed"}}, as: :turbo_stream
    assert_response :unprocessable_entity
    assert_select "turbo-stream[action='update'][targets=\"#dictionary_entry_#{@line.id} [data-inline-edit-target='errors']\"]"
  end

  test "saving a recording line with the flag on keeps its pencil and focus key" do
    Flipper.enable(:f259_line_editing)
    sign_in
    patch voice_recording_dictionary_entry_url(@recording, @line), params: {dictionary_entry: {translation: "changed"}}, as: :turbo_stream
    assert_response :success
    assert_select "#dictionary_entry_#{@line.id}[data-inline-edit-focus-key-value='dictionary_entry_#{@line.id}']"
    assert_select "#dictionary_entry_#{@line.id} button[aria-label='Edit this line']", 1
  end

  private

  def sign_in
    ApplicationController.any_instance.stubs(:current_user).returns(@editor)
  end

  def sign_out
    ApplicationController.any_instance.stubs(:current_user).returns(nil)
  end
end
