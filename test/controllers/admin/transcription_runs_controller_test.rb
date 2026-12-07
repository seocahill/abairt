require "test_helper"

module Admin
  class TranscriptionRunsControllerTest < ActionDispatch::IntegrationTest
    setup do
      @admin = users(:one)
      @admin.update(role: :admin)
      @recording = voice_recordings(:two)
      sign_in_as(@admin)
    end

    test "lists every run with its status and the lines waiting for review" do
      create_run(status: :failed, error: "Fotheidil said no")
      ready = create_run(status: :ready, fotheidil_video_id: "rerun-ready")
      ready.transcription_candidates.create!(kind: :new_segment, region_start: 1, region_end: 2, word_or_phrase: "líne nua")

      get admin_transcription_runs_path
      assert_response :success
      assert_select "h1", "Re-transcriptions"
      assert_select "tbody tr", 2
      assert_match "1 line", response.body
      assert_match "Fotheidil said no", response.body
      assert_select "a[href=?]", transcription_run_path(ready), text: "Review"
    end

    test "filters by status" do
      create_run(status: :ready, fotheidil_video_id: "rerun-ready")
      create_run(status: :failed, error: "boom")

      get admin_transcription_runs_path(status: "failed")
      assert_select "tbody tr", 1
      assert_match "boom", response.body
    end

    test "marks a run that never finished as lost" do
      run = create_run
      run.update_columns(created_at: 3.hours.ago)

      get admin_transcription_runs_path
      assert_select "tbody tr", 1
      assert_match "Lost", response.body
    end

    test "non-admins are redirected" do
      sign_in_as(users(:two))
      get admin_transcription_runs_path
      assert_redirected_to root_path
    end

    private

    # Runs are made closed so another can be created on the same recording.
    def create_run(status: :pending, **attrs)
      run = TranscriptionRun.create!(voice_recording: @recording, requested_by: @admin)
      run.update!(status:, finished_at: Time.current, **attrs) unless status == :pending
      run
    end

    def sign_in_as(user)
      user.regenerate_login_token if user.login_token.blank?
      post login_path, params: {token: user.login_token}
    end
  end
end
