require "test_helper"

# Changing a line's times through its edit form, and restoring an earlier
# version: the times and the clip never disagree, and a time change doesn't
# take the translation's credit.
class EntryTimingEditTest < ActionDispatch::IntegrationTest
  setup do
    @editor = users(:one)
    @editor.update_columns(role: User.roles[:teacher])
    ApplicationController.any_instance.stubs(:current_user).returns(@editor)
    Current.stubs(:user).returns(@editor)
    @entry = dictionary_entries(:one)
    @entry.update!(voice_recording: voice_recordings(:two), region_start: 1.0, region_end: 3.0, translator: users(:two))
    @entry.media.attach(io: File.open(file_fixture("sample.mp3")), filename: "old.mp3", content_type: "audio/mpeg")
  end

  def edit(**fields)
    patch dictionary_entry_url(@entry), params: {dictionary_entry: fields}
  end

  test "changing only the times leaves the translation's credit where it was" do
    DictionaryEntry.any_instance.stubs(:create_audio_snippet).returns(true)
    edit(region_start: 1.5, region_end: 3.5)

    assert_equal [1.5, users(:two)], [@entry.reload.region_start.to_f, @entry.translator]
  end

  test "changing the translation credits whoever changed it" do
    edit(translation: "a better translation")

    assert_equal @editor, @entry.reload.translator
  end

  test "the old clip stays until the new one is cut" do
    DictionaryEntry.any_instance.expects(:create_audio_snippet).with { @entry.reload.media.attached? }.returns(true)
    edit(region_start: 1.5)
  end

  test "if the clip for new times can't be cut, the old clip goes rather than play the wrong words" do
    DictionaryEntry.any_instance.stubs(:create_audio_snippet).raises(RuntimeError, "Failed to process audio segment")
    edit(region_start: 1.5)

    assert_equal 1.5, @entry.reload.region_start.to_f
    assert_not @entry.media.attached?
  end

  test "restoring an earlier version puts back its text and keeps the line's current times" do
    @entry.update!(word_or_phrase: "corrected text")
    text_version = @entry.versions.reorder(:id).last
    @entry.update!(region_start: 1.5, region_end: 3.5)

    post reify_url, params: {version_id: text_version.id}

    @entry.reload
    assert_equal text_version.reify.word_or_phrase, @entry.word_or_phrase
    assert_equal [1.5, 3.5], [@entry.region_start.to_f, @entry.region_end.to_f]
  end
end
