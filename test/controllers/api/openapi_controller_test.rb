# frozen_string_literal: true

require "test_helper"

module Api
  class OpenapiControllerTest < ActionDispatch::IntegrationTest
    # The paths and schema properties the document had when it was a Ruby hash
    # in this controller (#282). New ones may be added; none may go.
    def before_the_move = JSON.parse(file_fixture("openapi_before_282.json").read)

    def document
      get api_openapi_path
      assert_response :success
      response.parsed_body
    end

    test "serves the document with this server's address" do
      assert_equal "3.0.0", document["openapi"]
      assert_equal [{"url" => "http://www.example.com", "description" => "Current server"}], document["servers"]
    end

    test "keeps every path and operation it had before moving to a file" do
      before_the_move["paths"].each do |path, operations|
        assert_equal operations, document.dig("paths", path)&.keys & operations, "#{path} lost an operation"
      end
    end

    test "keeps every schema and property it had before moving to a file" do
      schemas = document.dig("components", "schemas")

      before_the_move["schemas"].each do |name, properties|
        assert_empty properties - schemas.dig(name, "properties").keys, "#{name} lost a property"
      end
    end

    test "needs no token" do
      get api_openapi_path

      assert_response :success
    end
  end
end
