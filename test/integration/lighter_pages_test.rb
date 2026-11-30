# frozen_string_literal: true

require "test_helper"

# Listeners download only what the page they are on needs (#210): no editor or
# video-call JavaScript, lazily loaded controllers, right-sized images.
class LighterPagesTest < ActionDispatch::IntegrationTest
  test "jitsi is gone" do
    assert_nil Rails.application.importmap.packages["jitsi"]
    assert_not Rails.root.join("vendor/javascript/jitsi.js").exist?
    assert_no_match(/jitsi/, Rails.root.join("app/javascript/application.js").read)
  end

  test "application.js no longer imports the rich-text editor" do
    assert_no_match(/trix|actiontext/, Rails.root.join("app/javascript/application.js").read)
  end

  test "controllers are lazily loaded" do
    index = Rails.root.join("app/javascript/controllers/index.js").read

    assert_match(/lazyLoadControllersFrom\("controllers", application\)/, index)
    assert_no_match(/^[^\/]*eagerLoadControllersFrom/, index)
  end

  test "a listener's page preloads the listening path and nothing it does not use" do
    get voice_recording_path(voice_recordings(:two))
    assert_response :success

    preloads = css_select("link[rel=modulepreload]").pluck("href")
    %w[controllers/index controllers/application].each do |name|
      assert(preloads.any? { it.include?("/#{name}-") }, "#{name} should be preloaded")
    end
    ApplicationHelper::LISTENING_CONTROLLERS.each do |name|
      assert(preloads.any? { it.include?("/controllers/#{name}_controller-") }, "#{name} should be preloaded")
    end
    %w[trix actiontext jitsi leaflet feather-icons recordrtc autocomplete popper activestorage
      controllers/map_controller controllers/audio_recorder_controller].each do |name|
      assert(preloads.none? { it.include?("/#{name}-") }, "#{name} should not be preloaded")
    end
    assert_select "script[type=module]", text: /import "trix"/, count: 0
  end

  test "every lazily loaded controller and library is still in the import map" do
    get root_path(locale: nil)
    follow_redirect! if response.redirect?

    imports = JSON.parse(css_select("script[type=importmap]").first.text)["imports"]
    %w[trix @rails/actiontext leaflet controllers/map_controller controllers/audio_recorder_controller].each do |name|
      assert imports.key?(name), "#{name} missing from the import map"
    end
  end

  test "the listening controllers all exist" do
    ApplicationHelper::LISTENING_CONTROLLERS.each do |name|
      assert Rails.root.join("app/javascript/controllers/#{name}_controller.js").exist?, name
    end
  end

  test "the admin email forms load the rich-text editor themselves" do
    admin = users(:one)
    admin.update!(role: :admin)
    admin.regenerate_login_token
    post login_path, params: {token: admin.login_token}

    [new_admin_email_path, edit_admin_email_path(emails(:one))].each do |path|
      get path
      assert_response :success, path
      assert_select "script[type=module]", {text: /import "trix"\nimport "@rails\/actiontext"/, count: 1}, path
      assert_select "trix-editor", 1, path
    end
  end

  test "home, sign-in and sign-up use the lighter images" do
    get home_path
    assert_select "video[poster*='person-speaking-'][poster$='.webp'][width=960][height=692]"
    %w[turassiar fng gi].each do |logo|
      assert_select "img[src*='/#{logo}-'][src$='.webp'][width][height=72].grayscale.opacity-70"
    end

    [login_path, new_registration_path].each do |path|
      get path
      assert_select "img[src*='person-speaking-'][src$='.webp'][width=960][height=692]", 1, path
    end
  end

  test "the images are sized for their display" do
    {"person-speaking.webp" => 120_000, "turassiar.webp" => 15_000, "fng.webp" => 15_000, "gi.webp" => 15_000}.each do |file, max|
      assert_operator Rails.root.join("app/assets/images", file).size, :<, max, file
    end
  end
end
