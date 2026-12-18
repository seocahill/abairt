# frozen_string_literal: true

require "test_helper"

module Api
  class IslandContextControllerTest < ActionDispatch::IntegrationTest
    setup do
      @user = users(:one)
      @user.regenerate_api_token
      @entry = dictionary_entries(:two)
    end

    def auth = {"Authorization" => "Bearer #{@user.api_token}"}

    test "needs a token" do
      post api_island_context_index_path, params: {description: "a pub"}, as: :json

      assert_response :unauthorized
    end

    test "returns the matching entries with attribution" do
      IslandContextService.any_instance.stubs(:call).returns([@entry])

      post api_island_context_index_path, params: {description: "Ordering drinks in a pub"}, headers: auth, as: :json

      assert_response :success
      json = response.parsed_body
      assert_equal [@entry.id], json["entries"].pluck("id")
      assert_equal({"count" => 1}, json["meta"])
      assert_equal Api::BaseController::ATTRIBUTION.stringify_keys, json["attribution"]
    end

    test "needs a description" do
      post api_island_context_index_path, params: {description: " "}, headers: auth, as: :json

      assert_response :unprocessable_content
    end
  end
end
