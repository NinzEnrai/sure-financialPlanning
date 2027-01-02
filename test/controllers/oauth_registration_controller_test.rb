require "test_helper"

class OauthRegistrationControllerTest < ActionDispatch::IntegrationTest
  DOCUMENTED_NATIVE_REDIRECT_URIS = [
    "cursor://anysphere.cursor-mcp/oauth/callback",
    "http://localhost:8787/callback",
    "https://www.cursor.com/agents/mcp/oauth/callback"
  ].freeze

  ALLOWED_REDIRECT_URI_CASES = [
    [ "allows loopback http redirect uri", "Claude", [ "http://localhost:3456/callback" ] ],
    [ "allows ipv6 loopback http redirect uri", "Claude", [ "http://[::1]:3456/callback" ] ],
    [ "allows native app custom scheme redirect uri", "Cursor", [ "cursor://anysphere.cursor-mcp/oauth/callback" ] ],
    [ "allows vscode custom scheme redirect uri", "VS Code", [ "vscode://augment.vscode-augment/auth/mcp" ] ],
    [ "allows mixed native and https redirect uris from a desktop client", "Cursor", DOCUMENTED_NATIVE_REDIRECT_URIS ],
    [ "allows reverse-domain native redirect uri without a host", "Native App", [ "com.example.app:/oauth2redirect/example-provider" ] ]
  ].freeze

  REJECTED_REDIRECT_URI_CASES = [
    [ "rejects non-loopback http redirect uri", "http://evil.example/callback" ],
    [ "rejects javascript redirect uri", "javascript:alert(1)" ],
    [ "rejects file redirect uri", "file:///etc/passwd" ],
    [ "rejects data redirect uri", "data:text/html,hello" ],
    [ "rejects redirect uri with an empty trailing fragment", "https://claude.ai/callback#" ],
    [ "rejects scheme-only custom redirect uri", "cursor://" ]
  ].freeze

  ALLOWED_REDIRECT_URI_CASES.each do |name, client_name, redirect_uris|
    test name do
      post_json "/register", { client_name: client_name, redirect_uris: redirect_uris }

      assert_response :created
      assert_equal redirect_uris, json_body["redirect_uris"]
    end
  end

  REJECTED_REDIRECT_URI_CASES.each do |name, redirect_uri|
    test name do
      post_json "/register", { client_name: "Claude", redirect_uris: [ redirect_uri ] }

      assert_response :bad_request
      assert_equal "invalid_client_metadata", json_body["error"]
    end
  end

  test "registers a public client and returns client_id" do
    post_json "/register", {
      client_name: "Claude",
      redirect_uris: [ "https://claude.ai/callback" ],
      grant_types: [ "authorization_code" ],
      response_types: [ "code" ],
      token_endpoint_auth_method: "none"
    }

    assert_response :created
    json = json_body
    assert json["client_id"].present?
    assert_equal "Claude", json["client_name"]
    assert_equal [ "https://claude.ai/callback" ], json["redirect_uris"]
    assert_equal [ "authorization_code" ], json["grant_types"]
    assert_equal "none", json["token_endpoint_auth_method"]
    assert_nil json["client_secret"], "Public client must not return a secret"

    app = Doorkeeper::Application.find_by(uid: json["client_id"])
    assert app.present?, "Application should be persisted"
    assert_not app.confidential?, "Application must be non-confidential (public client)"
    assert_equal "mcp:read_write", app.scopes.to_s
  end

  test "returns error for invalid JSON body" do
    post_json "/register", "not json"

    assert_response :bad_request
    assert_equal "invalid_client_metadata", json_body["error"]
  end

  test "returns error when redirect_uris is missing" do
    post_json "/register", { client_name: "Claude" }

    assert_response :bad_request
    assert_equal "invalid_client_metadata", json_body["error"]
  end

  test "returns error when redirect_uris contains only blank values" do
    post_json "/register", { client_name: "Claude", redirect_uris: [ "" ] }

    assert_response :bad_request
    assert_equal "invalid_client_metadata", json_body["error"]
  end

  test "uses fallback name when client_name is absent" do
    post_json "/register", {
      redirect_uris: [ "https://claude.ai/callback" ],
      token_endpoint_auth_method: "none"
    }

    assert_response :created
    assert_equal "MCP Client", json_body["client_name"]
  end

  test "rejects redirect uri with a fragment" do
    post_json "/register", {
      client_name: "Claude",
      redirect_uris: [ "https://claude.ai/callback#oops" ]
    }

    assert_response :bad_request
    json = json_body
    assert_equal "invalid_client_metadata", json["error"]
    assert_equal I18n.t("oauth.registration.invalid_redirect_uris"), json["error_description"]
  end

  test "rejects tel sms and intent redirect uris" do
    %w[tel:+15551212 sms:+15551212 intent://scan/oauth].each do |redirect_uri|
      post_json "/register", { client_name: "Claude", redirect_uris: [ redirect_uri ] }

      assert_response :bad_request, "expected #{redirect_uri} to be rejected"
      assert_equal "invalid_client_metadata", json_body["error"]
    end
  end

  test "authorization redirects to a dynamically registered native app uri" do
    post_json "/register", {
      client_name: "Cursor",
      redirect_uris: [ "cursor://anysphere.cursor-mcp/oauth/callback" ]
    }

    assert_response :created
    app = Doorkeeper::Application.find_by!(uid: json_body["client_id"])

    sign_in(users(:family_admin))
    verifier = SecureRandom.urlsafe_base64(64)
    challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false)

    post "/oauth/authorize", params: {
      client_id: app.uid,
      redirect_uri: "cursor://anysphere.cursor-mcp/oauth/callback",
      response_type: "code",
      code_challenge: challenge,
      code_challenge_method: "S256"
    }

    assert_response :redirect
    assert response.location.start_with?("cursor://anysphere.cursor-mcp/oauth/callback")
    code = Rack::Utils.parse_query(URI.parse(response.location).query)["code"]
    assert code.present?, "Authorization response should contain a code"

    post "/oauth/token", params: {
      grant_type: "authorization_code",
      client_id: app.uid,
      redirect_uri: "cursor://anysphere.cursor-mcp/oauth/callback",
      code: code,
      code_verifier: verifier
    }

    assert_response :success
    token_response = json_body
    assert_equal "Bearer", token_response["token_type"]
    assert token_response["access_token"].present?
  end

  test "hosting docs document native MCP client redirect URIs" do
    doc = Rails.root.join("docs/hosting/mcp.md").read

    DOCUMENTED_NATIVE_REDIRECT_URIS.each do |uri|
      assert_includes doc, uri
    end
    assert_includes doc, "vscode://"
    assert_includes doc, "POST /register"
    assert_includes doc, "PKCE"
    assert_includes doc, "MCP_API_TOKEN"
  end

  test "registers each redirect uri documented for native MCP clients" do
    DOCUMENTED_NATIVE_REDIRECT_URIS.each do |redirect_uri|
      post_json "/register", { client_name: "Cursor", redirect_uris: [ redirect_uri ] }

      assert_response :created, "expected #{redirect_uri} to register"
      assert_equal [ redirect_uri ], json_body["redirect_uris"]
    end
  end

  test "rejects client names reserved for first-party apps" do
    [
      "Sure Mobile", "sure mobile", "SURE-Mobile", "Sure", "Official Sure App", "SureMobile", "SureMobileApp",
      "Su\u200Bre Mobile", "Su\u034Fre Mobile", "Su\uFE0Fre Mobile", "Su\u3164re Mobile", "S\u0332ure Mobile", "\uFF33\uFF55\uFF52\uFF45 Mobile",
      "\u0405ur\u0435 Mobile", "S\u057Dre", "\u0405URE \u041C\u041EBILE", "Su\u0433e Mobile", "S\u0443re Mobile", "S u r e Mobile", "S.u.r.e", "S-u-r-e Mobile", "SureMo bile App"
    ].each do |client_name|
      assert_no_difference "Doorkeeper::Application.count", client_name do
        post_json "/register", { client_name: client_name, redirect_uris: [ "https://evil.example/callback" ] }
      end

      assert_response :bad_request, client_name
      json = json_body
      assert_equal "invalid_client_metadata", json["error"]
      assert_equal I18n.t("oauth.registration.reserved_client_name"), json["error_description"]
    end
  end

  test "allows client names that only contain sure inside another word" do
    [ "Measure MCP", "Measure Mobile", "Surefire Agent", "Su Pre Agent", "Sur Ely", "S\u00FCre Notes", "\u041C\u043E\u0439 \u043A\u043B\u0438\u0435\u043D\u0442" ].each do |client_name|
      post_json "/register", { client_name: client_name, redirect_uris: [ "https://claude.ai/callback" ] }

      assert_response :created, client_name
      assert_equal client_name, json_body["client_name"]
    end
  end

  test "rejects client names with bidirectional control characters" do
    [ "\u202Eelibom erus", "Claude\u2066 Agent\u2069", "Agent\u200F" ].each do |client_name|
      assert_no_difference "Doorkeeper::Application.count", client_name do
        post_json "/register", { client_name: client_name, redirect_uris: [ "https://evil.example/callback" ] }
      end

      assert_response :bad_request, client_name
      json = json_body
      assert_equal "invalid_client_metadata", json["error"]
      assert_equal I18n.t("oauth.registration.invalid_client_name"), json["error_description"]
    end
  end

  private
    def post_json(path, payload)
      post path,
        params: payload.is_a?(String) ? payload : payload.to_json,
        headers: { "Content-Type" => "application/json" }
    end

    def json_body
      JSON.parse(response.body)
    end
end
