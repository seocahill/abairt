# frozen_string_literal: true

require "test_helper"

class ApiDocsControllerTest < ActionDispatch::IntegrationTest
  test "tells apps how to credit Abairt, and documents the fields for it" do
    get api_docs_path

    assert_response :success
    assert_select "#crediting-abairt h2", "Crediting Abairt"
    assert_select "#crediting-abairt a[href=?]", "https://github.com/seocahill/abairt/blob/master/DATA_AND_API_TERMS.md"
    assert_select "code", "web_url"
    assert_select "h3", "Attribution"
  end
end
