require "test_helper"

module Admin
  class BackupsControllerTest < ActionDispatch::IntegrationTest
    RUNNING = {pid: "42", status: "sleeping", started: DateTime.new(2026, 12, 4, 9)}.freeze

    setup do
      @admin = users(:one)
      @admin.update(role: :admin)
    end

    test "non-admins are redirected" do
      sign_in_as(users(:two))
      get admin_backup_path
      assert_redirected_to root_path

      get admin_backup_path, headers: {"Turbo-Frame" => "backup_status"}
      assert_redirected_to root_path
    end

    test "the card for the overview: newest change in S3 and the last restore check" do
      travel_to Time.utc(2026, 12, 4, 12) do
        BackupCheck.create!(kind: "restore", database_name: "primary", ok: true, details: "users 9/9", created_at: 3.days.ago)
        status_with(replicas: [replica("primary", at: 2.minutes.ago), replica("vectors", at: 3.hours.ago)])
        sign_in_as(@admin)
        get admin_backup_path, headers: {"Turbo-Frame" => "backup_status"}
      end

      assert_response :success
      assert_select "header", false, "a frame response is the card alone"
      assert_select "turbo-frame#backup_status a[href=?][data-turbo-frame=_top][data-backup-status=ok]", admin_backup_path,
        text: /Backups\s+Newest change in S3: 2 minutes ago\s+·\s+Last restore check: 1 Dec\s+✓/
      assert_select "a.ring-red-600", false
    end

    test "the card turns red with the reason when something needs attention" do
      status_with(process: nil)
      sign_in_as(@admin)
      get admin_backup_path, headers: {"Turbo-Frame" => "backup_status"}

      assert_select "a[data-backup-status=problem].ring-red-600" do
        assert_select ".text-red-700", text: "Litestream is not running, so new changes are not reaching S3"
      end
    end

    test "before Litestream is set up, the card says so" do
      stub_status(configured: false, process: nil)
      sign_in_as(@admin)
      get admin_backup_path, headers: {"Turbo-Frame" => "backup_status"}

      assert_select "a[data-backup-status=problem]", text: /Nothing in S3 yet\s+·\s+No restore check yet/
      assert_select ".text-red-700", text: "Litestream is not set up: add litestream.replica_bucket to the credentials"
    end

    test "the page: Litestream's process, each database, the restore check and how to restore" do
      travel_to Time.utc(2026, 12, 4, 12) do
        BackupCheck.create!(kind: "restore", database_name: "primary", ok: false, details: "users: restored copy has 5 rows, live has 9")
        status_with(replicas: [replica("primary", at: 2.minutes.ago), replica("vectors", status: "no database")])
        sign_in_as(@admin)
        get admin_backup_path
      end

      assert_response :success
      assert_select "h1", "Backups"
      assert_select "nav[aria-label=Admin] a[aria-current=page]", text: "Backups"
      assert_select "[data-backup-status=problem]", text: "Vectors: Litestream says “no database”"
      assert_select "p", text: /Litestream is running \(pid 42, started 4 Dec 09:00 UTC\)/
      assert_select "tr[data-replica=primary]", text: /primary\s+✓ ok\s+.+\s+2 minutes ago\s+1/
      assert_select "tr[data-replica=vectors] td.text-red-700", text: "Vectors: Litestream says “no database”"
      assert_select "[data-restore-check=failed]", text: /4 Dec 12:00 UTC:\s+failed\s+\(users: restored copy has 5 rows, live has 9\)/
      assert_select "code", text: "bin/rails litestream:restore -- --database=storage/production.sqlite3"
    end

    test "the page before Litestream is set up has no database table" do
      stub_status(configured: false, process: nil)
      sign_in_as(@admin)
      get admin_backup_path

      assert_response :success
      assert_select "p", text: /Litestream is running/, count: 0
      assert_select "table", false
      assert_select "p", text: /No restore check yet/
    end

    private

    def status_with(process: RUNNING, replicas: [replica("primary"), replica("vectors")])
      stub_status(configured: true, process: process, replicas: replicas)
    end

    # Built before stubbing, or the stub would answer its own BackupStatus.new.
    def stub_status(...)
      status = BackupStatus.new(...)
      BackupStatus.stubs(:new).returns(status)
    end

    # A ReplicaStatus over canned `litestream status` and `ltx` output.
    def replica(database, at: 1.minute.ago, status: "ok")
      path = Rails.root.join("tmp/#{database}-backups-test.sqlite3")
      commands = stub(status: [{"status" => status}], ltx: [{"level" => 0, "timestamp" => at.utc.iso8601}])
      ReplicaStatus.new(database, path: path, commands: commands)
    end

    def sign_in_as(user)
      user.regenerate_login_token if user.login_token.blank?
      post login_path, params: {token: user.login_token}
    end
  end
end
