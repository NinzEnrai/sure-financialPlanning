require "test_helper"

class PwaControllerTest < ActionDispatch::IntegrationTest
  test "manifest exposes the mobile shortcuts" do
    get "/manifest"

    assert_response :success
    shortcuts = JSON.parse(response.body).fetch("shortcuts")
    assert_equal [ "/transactions/new", "/transactions" ], shortcuts.pluck("url")
  end

  test "manifest responds successfully for html accept headers" do
    get "/manifest", headers: { "Accept" => "text/html" }

    assert_response :success
    assert_equal "application/manifest+json", response.media_type
    assert_includes response.body, '"start_url": "/"'
    assert_includes response.body, '"display": "standalone"'
    refute_includes response.body, "display_override"
  end

  test "service worker responds successfully without origin or referer headers" do
    get "/service-worker", headers: {
      "Accept" => "*/*",
      "DNT" => "1",
      "Sec-GPC" => "1"
    }

    assert_response :success
    assert_equal "application/javascript", response.media_type
  end
end
