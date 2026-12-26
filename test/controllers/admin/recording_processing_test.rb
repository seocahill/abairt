require "test_helper"

module Admin
  # The Processing filter on the admin's Recordings page and its "Try again
  # now" (#295).
  class RecordingProcessingTest < ActionDispatch::IntegrationTest
    include ActiveJob::TestHelper

    setup do
      @admin = users(:one)
      @admin.update!(role: :admin)
      @waiting = voice_recordings(:one) # media, no lines, never sent
      @waiting.update_columns(created_at: 1.day.ago)
      Fotheidil::ApiService.any_instance.stubs(:key_status).returns({"tier" => "basic", "status" => "active", "tokens_left" => 499987})
    end

    def sign_in_as(user)
      user.regenerate_login_token if user.login_token.blank?
      post login_path, params: {token: user.login_token}
    end

    def recording(title, media: true, **attributes)
      VoiceRecording.create!(title:, owner: users(:one), **attributes).tap do |rec|
        rec.media.attach(io: StringIO.new("fake audio"), filename: "#{title.parameterize}.mp3", content_type: "audio/mpeg") if media
      end
    end

    def failed_recording(title = "Failed upload", **attributes)
      recording(title, diarization_data: {fotheidil_video_id: "4468"}, **attributes).tap do |rec|
        rec.transcription_failed!("Abair API 503: Service Unavailable")
      end
    end

    def row_for(rec) = css_select("[data-testid=processing-row]").find { |row| row.text.include?(rec.title) }

    test "lists a failed recording with its error, when it failed and Try again now" do
      failed = failed_recording
      sign_in_as(@admin)

      get admin_recordings_path(show: "processing")

      assert_response :success
      assert_select "a[aria-current=true]", text: /Processing/
      row = row_for(failed)
      assert_match "Failed", row.at_css("[data-testid=stage]").text
      assert_equal "Abair API 503: Service Unavailable", row.at_css("[data-testid=last-error]").text
      assert_equal "Abair API 503: Service Unavailable", row.at_css("[data-testid=last-error]")["title"]
      assert_match I18n.l(Time.iso8601(failed.reload.failed_at).in_time_zone, format: "%-d %b, %H:%M"), row.text
      assert_match "4468", row.text
      assert row.at_css("form[action='#{admin_recording_processing_path(failed)}'] button"), "Try again now"
      assert_equal "Try again now", row.at_css("form button").text.strip
    end

    test "transcribing and making lines, with no button" do
      transcribing = recording("Transcribing", diarization_status: "processing", diarization_data: {fotheidil_video_id: "4471", submitted_at: 12.minutes.ago.iso8601})
      segments = Array.new(730) { |i| {"startTimeSeconds" => i, "endTimeSeconds" => i + 1} }
      lines = recording("Making lines", diarization_status: "processing", dictionary_entries_count: 412,
        diarization_data: {fotheidil_video_id: "4470", segments:})
      sign_in_as(@admin)

      get admin_recordings_path(show: "processing")

      assert_match "Transcribing · 12 min", row_for(transcribing).at_css("[data-testid=stage]").text
      assert_match "Making lines · 412 of 730", row_for(lines).at_css("[data-testid=stage]").text
      [transcribing, lines].each { |rec| assert_nil row_for(rec).at_css("form"), rec.title }
    end

    test "completed and skipped recordings are not listed" do
      voice_recordings(:two) # completed fixture
      skipped = recording("Skipped import", import_status: "skipped")
      sign_in_as(@admin)

      get admin_recordings_path(show: "processing")

      assert_select "[data-testid=processing-row]", 1
      assert_nil row_for(voice_recordings(:two))
      assert_nil row_for(skipped)
      assert row_for(@waiting)
    end

    test "waiting to start can be tried; a failed recording with no media says so instead" do
      no_media = recording("Lost download", media: false, import_status: "failed")
      sign_in_as(@admin)

      get admin_recordings_path(show: "processing")

      assert_match "Waiting to start", row_for(@waiting).text
      assert row_for(@waiting).at_css("form button")
      assert_nil row_for(no_media).at_css("form")
      assert_match "No media", row_for(no_media).text
    end

    test "Try again now queues the job with the stored abair.ie job id and returns to the filter" do
      failed = failed_recording
      sign_in_as(@admin)

      assert_enqueued_with(job: ProcessFotheidilVideoJob, args: [failed.id, "4468"]) do
        post admin_recording_processing_path(failed)
      end

      assert_redirected_to admin_recordings_path(show: "processing")
      follow_redirect!
      assert_match "Queued: Failed upload", response.body
    end

    test "Try again now on a recording that is still transcribing, or has no media, queues nothing" do
      transcribing = recording("Transcribing", diarization_status: "processing", diarization_data: {fotheidil_video_id: "4471"})
      no_media = recording("Lost download", media: false, import_status: "failed")
      sign_in_as(@admin)

      assert_no_enqueued_jobs(only: ProcessFotheidilVideoJob) do
        post admin_recording_processing_path(transcribing)
        assert_redirected_to admin_recordings_path(show: "processing")
        post admin_recording_processing_path(no_media)
        assert_redirected_to admin_recordings_path(show: "processing")
      end
    end

    test "Try again now on a completed or skipped recording queues nothing: it isn't listed" do
      completed = voice_recordings(:two)
      skipped = recording("Skipped failed", import_status: "skipped", diarization_status: "failed")
      old = recording("Old pipeline", dictionary_entries_count: 3)
      sign_in_as(@admin)

      assert_no_enqueued_jobs(only: ProcessFotheidilVideoJob) do
        [completed, skipped, old].each do |rec|
          post admin_recording_processing_path(rec)
          assert_redirected_to admin_recordings_path(show: "processing")
        end
      end
    end

    test "once queued, the row says so instead of offering the button again, and a second press queues nothing" do
      failed = failed_recording
      SolidQueue::Job.create!(class_name: "ProcessFotheidilVideoJob", queue_name: "default", arguments: {"arguments" => [failed.id, "4468"]})
      sign_in_as(@admin)

      get admin_recordings_path(show: "processing")
      assert_nil row_for(failed).at_css("form")
      assert_match "Queued", row_for(failed).text

      assert_no_enqueued_jobs(only: ProcessFotheidilVideoJob) { post admin_recording_processing_path(failed) }
    ensure
      SolidQueue::Job.delete_all
    end

    test "search on the Processing filter, kept through Try again now" do
      failed = failed_recording
      sign_in_as(@admin)

      get admin_recordings_path(show: "processing", q: "Failed up")
      assert_select "[data-testid=processing-row]", 1
      assert row_for(failed)
      assert_select "form[action=?]", admin_recording_processing_path(failed, q: "Failed up")

      post admin_recording_processing_path(failed, q: "Failed up")
      assert_redirected_to admin_recordings_path(show: "processing", q: "Failed up")
    end

    test "a non-admin is turned away from the filter and the button, as from the rest of /admin" do
      failed = failed_recording
      sign_in_as(users(:two))

      get admin_root_path
      expected = response.location
      assert_redirected_to root_path

      get admin_recordings_path(show: "processing")
      assert_redirected_to expected

      assert_no_enqueued_jobs(only: ProcessFotheidilVideoJob) do
        post admin_recording_processing_path(failed)
      end
      assert_redirected_to expected
    end

    test "signed out is turned away too" do
      failed = failed_recording

      assert_no_enqueued_jobs(only: ProcessFotheidilVideoJob) { post admin_recording_processing_path(failed) }
      assert_redirected_to root_path
    end

    test "the abair.ie card shows the tier and tokens left" do
      sign_in_as(@admin)
      get admin_recordings_path(show: "processing")

      assert_select "[data-testid=abair-status]", text: /basic\s+tier · 499,987\s+tokens left/
    end

    test "abair.ie unreachable: the page still renders and says so" do
      Fotheidil::ApiService.any_instance.stubs(:key_status).raises(Fotheidil::ApiService::Error, "Abair API 403: No active Billing-Key")
      sign_in_as(@admin)

      get admin_recordings_path(show: "processing")

      assert_response :success
      assert_select "[data-testid=abair-status]", text: /Couldn't reach abair.ie just now/
      assert_select "[data-testid=abair-status] a[href=?]", "https://status.abair.ie/status/main"
    end

    test "a second load within ten minutes doesn't ask abair.ie again" do
      original = Rails.cache
      Rails.cache = ActiveSupport::Cache::MemoryStore.new
      Fotheidil::ApiService.any_instance.expects(:key_status).once.returns({"tier" => "basic", "tokens_left" => 10})
      sign_in_as(@admin)

      get admin_recordings_path(show: "processing")
      travel 9.minutes do
        get admin_recordings_path(show: "processing")
      end
      assert_select "[data-testid=abair-status]", text: /basic/
    ensure
      Rails.cache = original
    end

    test "the next automatic try, on failed rows, when the fixer is scheduled" do
      failed = failed_recording
      SolidQueue::RecurringTask.create!(key: "fotheidil_fixer", class_name: "FotheidilFixerJob", schedule: "every 6 hours", queue_name: "default")
      no_media = recording("Lost download", media: false, import_status: "failed")
      sign_in_as(@admin)

      get admin_recordings_path(show: "processing")

      assert_match(/Next automatic try in/, row_for(failed).text)
      refute_match(/Next automatic try/, row_for(@waiting).text)
      refute_match(/Next automatic try/, row_for(no_media).text, "the fixer only retries recordings with media")
    ensure
      SolidQueue::RecurringTask.where(key: "fotheidil_fixer").delete_all
    end

    test "nothing processing" do
      @waiting.media.purge
      sign_in_as(@admin)

      get admin_recordings_path(show: "processing")

      assert_select "[data-testid=processing-row]", 0
      assert_select "p", text: "Nothing is processing, and nothing has failed."
    end

    test "the Processing pill counts failures on every filter, and only when there are some" do
      sign_in_as(@admin)
      get admin_recordings_path
      assert_select "a[href=?]", admin_recordings_path(show: "processing"), text: "Processing"

      failed_recording
      get admin_recordings_path
      assert_select "a[href=?] span", admin_recordings_path(show: "processing"), text: "1 failed"
    end

    test "the same queries for one row as for thirty" do
      failed_recording("First")
      sign_in_as(@admin)
      one = count_queries { get admin_recordings_path(show: "processing") }

      29.times { |i| failed_recording("Failed #{i}") }
      thirty = count_queries { get admin_recordings_path(show: "processing") }

      assert_select "[data-testid=processing-row]", 30
      assert_equal one, thirty
    end

    def count_queries(&block)
      count = 0
      counter = ->(*, payload) { count += 1 unless payload[:name].in?(["SCHEMA", "TRANSACTION"]) || payload[:cached] }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &block)
      count
    end
  end
end
