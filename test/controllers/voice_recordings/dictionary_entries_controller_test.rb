require "test_helper"

class VoiceRecordings::DictionaryEntriesControllerTest < ActionDispatch::IntegrationTest
  setup do
    ApplicationController.any_instance.stubs(:current_user).returns(users(:one))
    # Mock audio snippet creation to avoid file system dependencies in tests
    DictionaryEntry.any_instance.stubs(:create_audio_snippet).returns(true)
  end

  test "an updated entry keeps tap-to-seek when the listening flag is on" do
    recording = voice_recordings(:one)
    entry = DictionaryEntry.create!(voice_recording: recording, speaker: users(:one), owner: users(:one),
      word_or_phrase: "x", region_start: 1, region_end: 2)

    Flipper.enable(:f81_listening_controls)
    patch voice_recording_dictionary_entry_url(recording, entry), params: {dictionary_entry: {translation: "y"}}, as: :turbo_stream
    assert_select "#dictionary_entry_#{entry.id}[data-controller~='line-seek']"

    Flipper.disable(:f81_listening_controls)
    patch voice_recording_dictionary_entry_url(recording, entry), params: {dictionary_entry: {translation: "z"}}, as: :turbo_stream
    assert_select "#dictionary_entry_#{entry.id}[data-controller~='line-seek']", false
  end

  test "should create dictionary_entry" do
    assert_difference('DictionaryEntry.count') do
      @voice_recording = voice_recordings(:one)
      post voice_recording_dictionary_entries_url(@voice_recording), params: { dictionary_entry: { translation: "something", word_or_phrase: "rud éicint", voice_recording_id: @voice_recording.id, region_id: 1, region_start: 4.0, region_end: 10.0 } }
    end

    assert_redirected_to voice_recording_url(@voice_recording)
  end

  # #293: a request can't wait for a job retry, so the line is kept without
  # its transcription, as before the rate limit was raised.
  test "an abair.ie rate limit while cutting the clip still saves the line" do
    DictionaryEntry.any_instance.stubs(:create_audio_snippet).raises(Asr::AbairClient::RateLimited, "abair.ie API 429")
    recording = voice_recordings(:one)

    assert_difference("DictionaryEntry.count") do
      post voice_recording_dictionary_entries_url(recording), params: {dictionary_entry: {voice_recording_id: recording.id, region_id: 1, region_start: 4.0, region_end: 10.0}}
    end

    assert_redirected_to voice_recording_url(recording)
  end

  test "should create dictionary_entry with new speaker" do
    translation = SecureRandom.alphanumeric
    assert_difference('DictionaryEntry.count') do
      @voice_recording = voice_recordings(:one)
      post voice_recording_dictionary_entries_url(@voice_recording), params: { dictionary_entry: { translation: translation, word_or_phrase: "rud éicint", voice_recording_id: @voice_recording.id, region_id: 1, region_start: 4.0, region_end: 10.0} }
    end

    assert_equal translation, DictionaryEntry.last.translation
    assert_equal "Temporary", DictionaryEntry.last.speaker.name
    assert_redirected_to voice_recording_url(@voice_recording)
  end

  test "should update dictionary_entry via turbo stream" do
    @voice_recording = voice_recordings(:one)
    @entry = dictionary_entries(:with_temp_speaker)

    new_word_or_phrase = "updated word"
    new_translation = "updated translation"

    patch voice_recording_dictionary_entry_url(@voice_recording, @entry),
          params: { dictionary_entry: { word_or_phrase: new_word_or_phrase, translation: new_translation } },
          headers: { "Accept" => "text/vnd.turbo-stream.html" }

    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type

    @entry.reload
    assert_equal new_word_or_phrase, @entry.word_or_phrase
    assert_equal new_translation, @entry.translation
  end
end
