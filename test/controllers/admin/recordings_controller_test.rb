require "test_helper"

module Admin
  class RecordingsControllerTest < ActionDispatch::IntegrationTest
    setup do
      ApplicationController.any_instance.stubs(:current_user).returns(users(:admin))
      ApplicationController.any_instance.stubs(:admin_user?).returns(true)
      ApplicationController.any_instance.stubs(:ensure_admin).returns(true)
      DictionaryEntry.delete_all
      VoiceRecording.update_all(dictionary_entries_count: 0)
      @recording = voice_recordings(:one)
      2.times do
        DictionaryEntry.create!(voice_recording: @recording, speaker: users(:speaker), owner: users(:one),
          word_or_phrase: "líne", translation: "line", region_start: 1, region_end: 2)
      end
    end

    test "lists recordings that need checking, with how far each has got" do
      get admin_recordings_path

      assert_response :success
      assert_select "h1", "Recordings"
      assert_select "[data-testid=overall-progress]", text: /0 of 2 lines checked/
      assert_select "[data-testid=recording-row]", 1
      assert_select "[data-testid=recording-row] a[href=?]", voice_recording_path(@recording)
      assert_select "a[aria-current=true]", text: "Needs checking"
    end

    test "Check links to check mode only when it is on" do
      get admin_recordings_path
      assert_select "a[href=?]", voice_recording_check_path(@recording), false

      Flipper.enable(:f140_check_mode)
      get admin_recordings_path
      assert_select "a[href=?]", voice_recording_check_path(@recording), text: "Check"
    end

    test "filters and search" do
      get admin_recordings_path(show: "unnamed_speakers")
      assert_select "[data-testid=recording-row]", 0
      assert_select "a[aria-current=true]", text: "Unnamed voices"

      get admin_recordings_path(show: "all", q: "no such title anywhere")
      assert_select "[data-testid=recording-row]", 0
    end

    test "is in the admin sidebar under Transcription" do
      get admin_recordings_path
      assert_select "nav[aria-label=Admin] a[aria-current=page]", text: "Recordings"
    end
  end
end
