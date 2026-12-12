require "test_helper"

module Admin
  class DashboardsControllerTest < ActionDispatch::IntegrationTest
    ALWAYS_LISTED = %w[/admin/recordings /admin/assistant_edits /admin/transcription_runs
      /admin/users /flipper /jobs /admin/api].freeze
    # Out of the navigation, not gone: still routed, and back with one line in
    # AdminNavigation.
    UNLISTED = %w[/admin_emails /admin/locations /admin/questions /admin/training_progress].freeze
    RETIRED = %w[/admin/media_imports /admin/data_dashboard /admin/asr /admin/island_context_playground].freeze

    setup do
      @admin = users(:one)
      @admin.update(role: :admin)
    end

    test "an admin sees a link to every admin page, including Flipper and Jobs" do
      sign_in_as(@admin)
      get admin_root_path
      assert_response :success
      ALWAYS_LISTED.each { |path| assert_select "nav[aria-label=Admin] a[href=?]", path, true, "missing #{path}" }
    end

    test "pages outside transcription are out of the navigation but still work" do
      sign_in_as(@admin)
      get admin_root_path
      UNLISTED.each { |path| assert_select "nav[aria-label=Admin] a[href=?]", path, false, "#{path} is still listed" }

      UNLISTED.each do |path|
        get path
        assert_response :success, path
      end
    end

    test "retired pages (#203) are gone: not linked, and not routed" do
      sign_in_as(@admin)
      get admin_root_path
      assert_response :success
      RETIRED.each { |path| assert_select "a[href^=?]", path, false, "#{path} is still linked" }
      assert_select "main h2", text: "Imports", count: 0

      RETIRED.each do |path|
        get path
        assert_response :not_found, path
      end
    end

    test "before any backup has run, the System section says so without an error" do
      sign_in_as(@admin)
      get admin_root_path
      assert_select "[data-backup-status=ok]", text: /No snapshot yet\s+·\s+No restore check yet/
    end

    test "the System section shows the last snapshot and restore check" do
      travel_to Time.zone.local(2026, 12, 2, 12) do
        BackupCheck.create!(kind: "snapshot", database_name: "primary", ok: true, created_at: 2.hours.ago)
        BackupCheck.create!(kind: "restore", database_name: "primary", ok: true, created_at: 1.day.ago)
        sign_in_as(@admin)
        get admin_root_path
      end
      assert_select "section", text: /System/ do
        assert_select "[data-backup-status=ok]", text: /Last snapshot: about 2 hours ago \(primary\)\s+·\s+Last restore check: 1 Dec\s+✓/
      end
    end

    test "the backup line turns red with the reason when something needs attention" do
      BackupCheck.create!(kind: "snapshot", database_name: "primary", ok: true, created_at: 13.hours.ago)
      sign_in_as(@admin)
      get admin_root_path
      assert_select "[data-backup-status=problem].ring-red-600" do
        assert_select ".text-red-700", text: "Primary snapshot is older than 12 hours"
      end
    end

    test "the admin sidebar on other admin pages links every admin page" do
      sign_in_as(@admin)
      get admin_users_path
      ALWAYS_LISTED.each { |path| assert_select "nav[aria-label=Admin] a[href=?]", path, true, "missing #{path}" }
      assert_select "nav[aria-label=Admin] a[href=?]", admin_root_path
    end

    test "no admin link leaves the admin area: no Tags (a JSON endpoint) or public Speakers page" do
      sign_in_as(@admin)
      get admin_root_path
      assert_select "a[href=?]", "/tags", false
      assert_select "nav[aria-label=Admin] a[href=?]", "/users", false
      assert_select "[data-admin-menu] a[href=?]", "/users", false
    end

    test "the learner's question screen is not an admin page" do
      sign_in_as(@admin)
      get new_question_path
      assert_response :success
      assert_select "nav[aria-label=Admin]", false
      assert_select "a[href=?][aria-current]", "/admin", false
    end

    test "the sidebar marks the current page, and pages under it" do
      sign_in_as(@admin)
      get admin_users_path
      assert_select "nav[aria-label=Admin] a[aria-current=page]", count: 1, text: "Users"

      get edit_admin_user_path(users(:two))
      assert_select "nav[aria-label=Admin] a[aria-current=page]", count: 1, text: "Users"

      get admin_root_path
      assert_select "nav[aria-label=Admin] a[aria-current=page]", count: 1, text: "Inbox"
    end

    test "the top bar's Admin link is marked on admin pages only" do
      sign_in_as(@admin)
      get admin_questions_path
      assert_select "a[href=?][aria-current=true]", "/admin", text: "Admin"
      get home_path
      assert_select "a[href=?][aria-current]", "/admin", false
    end

    test "the phone menu lists the admin pages for admins, on any page" do
      sign_in_as(@admin)
      get home_path
      ALWAYS_LISTED.each { |path| assert_select "[data-admin-menu] a[href=?]", path, true, "missing #{path}" }
      assert_select "[data-admin-menu] a[href=?]", admin_root_path
      assert_select "nav[aria-label=Admin]", false
    end

    test "Flipper and Jobs load as full pages, not through Turbo" do
      sign_in_as(@admin)
      get admin_root_path
      %w[/flipper /jobs].each do |path|
        assert_select "main a[href=?][data-turbo=false]", path
        assert_select "nav[aria-label=Admin] a[href=?][data-turbo=false]", path
      end
      assert_select "nav[aria-label=Admin] a[href=?][data-turbo]", "/admin/users", false
    end

    test "Flipper and Jobs link back to the admin overview" do
      assert_equal "/admin", Flipper::UI.configuration.application_href
      assert_equal "/admin", MissionControl::Jobs.back_to_main_app_path
    end

    test "non-admins are redirected and see no admin links" do
      sign_in_as(users(:two))
      get admin_root_path
      assert_redirected_to root_path
      follow_redirect!
      assert_select "a[href=?]", "/admin", false
      assert_select "nav[aria-label=Admin]", false
      assert_select "[data-admin-menu]", false
    end

    test "the main menu has an Admin link for admins only" do
      get home_path
      assert_select "a[href=?]", "/admin", false
      sign_in_as(users(:two))
      get home_path
      assert_response :success
      assert_select "a[href=?]", "/admin", false
      assert_select "[data-admin-menu]", false
      sign_in_as(@admin)
      get home_path
      assert_select "nav a[href=?]", "/admin"
    end

    private

    def sign_in_as(user)
      user.regenerate_login_token if user.login_token.blank?
      post login_path, params: {token: user.login_token}
    end
  end
end
