require "test_helper"

# Litestream must replicate the databases that can't be rebuilt, at the paths
# production actually uses (#243).
class LitestreamConfigTest < ActiveSupport::TestCase
  test "replicates primary and vectors, at their production paths, to S3" do
    production = ActiveRecord::Base.configurations.configs_for(env_name: "production").to_h { [it.name, it.database] }
    replicated = config.fetch("dbs").pluck("path")

    assert_equal production.values_at("primary", "vectors"), replicated
    refute_includes replicated, production.fetch("queue"), "Solid Queue rebuilds the queue database"
    assert config.fetch("dbs").all? { it.dig("replica", "type") == "s3" && it.dig("replica", "bucket") == "$LITESTREAM_REPLICA_BUCKET" }
  end

  test "the production databases stay where they are on the volume" do
    production = ActiveRecord::Base.configurations.configs_for(env_name: "production").to_h { [it.name, it.database] }

    assert_equal({"primary" => "storage/production.sqlite3", "queue" => "storage/queue_production.sqlite3", "vectors" => "storage/vectors_production.sqlite3"}, production)
  end

  # Without the file in the image, Litestream exits at boot and takes Puma
  # with it.
  test "goes into the Docker image" do
    ignored = Rails.root.join(".dockerignore").readlines(chomp: true).map(&:strip)

    assert_empty ignored.grep(/litestream|\Aconfig/), "config/litestream.yml must not be in .dockerignore"
  end

  test "keeps 30 days" do
    assert_equal "720h", config.dig("snapshot", "retention")
  end

  # -no-expand-env keeps the $VARIABLES as written, so this runs without
  # credentials or a network.
  test "Litestream reads this file and lists both databases" do
    listed = Litestream::Commands.databases(:json => true, "-no-expand-env" => nil).pluck("path")

    assert_equal %w[storage/production.sqlite3 storage/vectors_production.sqlite3].map { Rails.root.join(it).to_s }, listed
  end

  private

  def config
    YAML.load_file(Rails.root.join("config/litestream.yml"))
  end
end
