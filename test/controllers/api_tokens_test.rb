require "test_helper"

# Settings → API tokens: make one (shown once), see them, revoke one.
class ApiTokensTest < ActionDispatch::IntegrationTest
  setup do
    @org = organizations(:one)
    sign_in_as_launchpad_user(@org)
    get settings_path   # the first request is what makes the signed-in person's row
  end

  def user = @org.users.find_by!(launchpad_public_id: "u-#{@org.id}")

  test "Settings links to the page" do
    get settings_path
    assert_select "a[href=?]", api_tokens_path
  end

  test "making a token shows it once" do
    assert_difference -> { ApiToken.count }, 1 do
      post api_tokens_path, params: { api_token: { name: "Laptop", scope: "read" } }
    end
    assert_response :created
    assert_equal "no-store", response.headers["Cache-Control"], "the page showing the token is not kept"
    assert_select "meta[name='turbo-cache-control'][content='no-cache']"
    token = ApiToken.last
    assert_equal [ "Laptop", "read", user ], [ token.name, token.scope, token.user ]

    shown = css_select("[data-api-token]").first["data-api-token"]
    assert_match(/\Apd_/, shown)
    assert_equal token, ApiToken.authenticate(shown)
    assert_select "tr##{dom_id(token)}", text: /Laptop/

    get api_tokens_path
    assert_no_match(/#{shown}/, response.body, "it is not shown again")
    assert_select "tr##{dom_id(token)}", text: /…#{token.last_four}/
  end

  test "in the browser the new token arrives as a Turbo stream" do
    post api_tokens_path, params: { api_token: { name: "Laptop", scope: "write" } }, as: :turbo_stream
    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_select "turbo-stream[action=replace][target=?]", dom_id(@org, :api_tokens)
    assert_match(/pd_[A-Za-z0-9]{40}/, response.body)
    assert ApiToken.last.write?
  end

  test "a token without a name is refused" do
    assert_no_difference -> { ApiToken.count } do
      post api_tokens_path, params: { api_token: { name: "", scope: "read" } }
    end
    assert_response :unprocessable_entity
    assert_select ".form-errors"
  end

  test "a scope the form doesn't offer is refused" do
    post api_tokens_path, params: { api_token: { name: "Laptop", scope: "admin" } }
    assert_response :unprocessable_entity
  end

  test "revoking a token ends it and keeps it listed as revoked" do
    token = ApiToken.issue!(user: user, name: "Laptop")

    delete api_token_path(token)
    assert_redirected_to api_tokens_path
    assert token.reload.revoked?
    follow_redirect!
    assert_select "tr##{dom_id(token)}", text: /Revoked/
    assert_select "tr##{dom_id(token)} form", false
  end

  test "another organization's token can't be revoked" do
    stranger = Organization.create!(name: "Other").users.create!(email_address: "them@example.com", launchpad_public_id: SecureRandom.uuid)
    other = ApiToken.issue!(user: stranger, name: "Theirs")
    delete api_token_path(other)
    assert_response :not_found
    assert_not other.reload.revoked?
  end

  test "someone the hub no longer lets in loses their tokens when they next come by" do
    token = ApiToken.issue!(user: user, name: "Laptop")
    payload = { sub: "u-#{@org.id}", email: "joel@example.com", name: "Joel", apps: [ "something_else" ],
                iat: Time.current.to_i, exp: 1.hour.from_now.to_i, iss: Ee::Jwt.issuer }
    cookies[Ee::Jwt::COOKIE_NAME.to_s] = ::JWT.encode(payload, Rails.application.credentials.ee_jwt_secret, "HS256")

    get settings_path
    assert_response :forbidden
    assert token.reload.revoked?
  end

  test "signed out, the page is not shown" do
    cookies.delete(Ee::Jwt::COOKIE_NAME.to_s)
    get api_tokens_path
    assert_response :redirect
  end
end
