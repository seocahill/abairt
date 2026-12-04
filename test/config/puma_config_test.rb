require "test_helper"
require "puma/configuration"

# Puma stops when Litestream exits, and Litestream exits without a replica
# bucket, so config/puma.rb only runs it in production once the bucket is in
# the credentials (#243).
class PumaConfigTest < ActiveSupport::TestCase
  test "runs Litestream in production once a replica bucket is set" do
    assert_includes plugins(env: "production", bucket: "abairt-db"), litestream
  end

  test "doesn't run Litestream in production without a replica bucket" do
    refute_includes plugins(env: "production", bucket: nil), litestream
  end

  test "doesn't run Litestream outside production" do
    refute_includes plugins(env: "development", bucket: "abairt-db"), litestream
  end

  private

  def litestream
    Puma::Plugins.find("litestream")
  end

  def plugins(env:, bucket:)
    Rails.stubs(:env).returns(ActiveSupport::EnvironmentInquirer.new(env))
    Rails.application.credentials.stubs(:dig).with(:litestream, :replica_bucket).returns(bucket)
    config = Puma::Configuration.new({}, {}, {}) { |_user, file| file.load Rails.root.join("config/puma.rb").to_s }
    config.load
    # Puma has no public reader for the loaded plugins.
    config.plugins.instance_variable_get(:@instances).map(&:class)
  end
end
