# frozen_string_literal: true

# Fills the $VARIABLES in config/litestream.yml from the encrypted credentials
# (#243). Add them with `bin/rails credentials:edit`:
#
#   litestream:
#     replica_bucket: abairt-db
#     replica_region: eu-west-1
#     replica_key_id: …
#     replica_access_key: …
#
# Until replica_bucket is set Litestream doesn't start (config/puma.rb) and the
# admin dashboard's backup card says so.
Rails.application.configure do
  litestream = Rails.application.credentials.litestream || {}

  config.litestream.replica_bucket = litestream[:replica_bucket]
  config.litestream.replica_region = litestream[:replica_region]
  config.litestream.replica_key_id = litestream[:replica_key_id]
  config.litestream.replica_access_key = litestream[:replica_access_key]
end
