require "test_helper"
require "active_storage/service/cloudflare_service"

# Production stores files in Cloudflare R2, which rejects an upload carrying
# two checksums. Active Storage sends Content-MD5, so the AWS SDK must not
# add its own CRC32 as well. Built from config/storage.yml, with a stubbed
# client: nothing is sent anywhere.
class CloudflareStorageTest < ActiveSupport::TestCase
  def cloudflare_service
    configs = Rails.configuration.active_storage.service_configurations.deep_dup
    configs["cloudflare"].merge!("stub_responses" => true, "endpoint" => "https://account.r2.cloudflarestorage.com", "bucket" => "abairt")
    ActiveStorage::Service.configure(:cloudflare, configs)
  end

  test "an upload sends Content-MD5 and no second checksum" do
    service = cloudflare_service
    sent = nil
    service.client.client.handle(step: :send, priority: 0) do |context|
      sent = context.http_request.headers.to_h.keys.grep(/md5|checksum/i)
      Seahorse::Client::Response.new(context:)
    end

    service.upload("clip", StringIO.new("clip bytes"), checksum: OpenSSL::Digest::MD5.base64digest("clip bytes"))

    assert_equal ["content-md5"], sent
  end
end
