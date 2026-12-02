require "test_helper"

# What every API request shares: a bearer token, JSON in and out, one error shape.
class Api::V1::BaseTest < ActionDispatch::IntegrationTest
  setup do
    @org  = organizations(:one)
    Organization.where.not(id: @org.id).destroy_all
    @user = users(:one)
    @org.settings.update!(financial_year_end_month: 6, lock_date: Date.new(2026, 3, 31))
    @token = ApiToken.issue!(user: @user, name: "Laptop")
  end

  def bearer(token = @token) = { "Authorization" => "Bearer #{token.plaintext}" }
  def json = response.parsed_body

  test "without a token: 401, as JSON, saying how to sign in" do
    get "/api/v1/me"

    assert_response :unauthorized
    assert_equal "application/json", response.media_type
    assert_equal "unauthorized", json.dig("error", "code")
    assert_match(/token/i, json.dig("error", "message"))
    assert_match(/\ABearer/, response.headers["WWW-Authenticate"])
  end

  test "a wrong or revoked token: 401" do
    get "/api/v1/me", headers: { "Authorization" => "Bearer pd_#{'x' * 40}" }
    assert_response :unauthorized

    @token.revoke!
    get "/api/v1/me", headers: bearer
    assert_response :unauthorized
  end

  test "the browser's sign-in cookie is not a way in" do
    sign_in_as_launchpad_user(@org)
    get "/api/v1/me"
    assert_response :unauthorized
  end

  test "me: who the token acts as, and what it may do" do
    get "/api/v1/me", headers: bearer

    assert_response :success
    assert_equal({ "id" => @user.id, "name" => "User One", "email_address" => "one@example.com" }, json["user"])
    assert_equal({ "id" => @token.id, "name" => "Laptop", "scope" => "read" }, json["token"].slice("id", "name", "scope"))
    assert_no_match(/#{@token.plaintext}|digest/, response.body)
  end

  test "organization: its name and how its books are kept" do
    get "/api/v1/organization", headers: bearer

    assert_response :success
    assert_equal @org.id, json["id"]
    assert_equal @org.name, json["name"]
    assert_equal 6, json["financial_year_end_month"]
    assert_equal "2026-03-31", json["lock_date"]
  end

  test "the answer is JSON whatever was asked for" do
    get "/api/v1/me.html", headers: bearer
    assert_equal "application/json", response.media_type
    get "/api/v1/me", headers: bearer.merge("Accept" => "text/html")
    assert_equal "application/json", response.media_type
  end

  test "an address that isn't there: 404 in the same shape" do
    get "/api/v1/nothing_here", headers: bearer
    assert_response :not_found
    assert_equal "not_found", json.dig("error", "code")
  end

  test "a read token may not write" do
    post "/api/v1/me", headers: bearer
    assert_response :forbidden
    assert_equal "forbidden", json.dig("error", "code")
  end

  test "too many requests: 429 in the same shape" do
    stub_method(Rails.cache, :increment, ->(*, **) { 10_000 }) { get "/api/v1/me", headers: bearer }
    assert_response :too_many_requests
    assert_equal "rate_limited", json.dig("error", "code")
  end

  test "one rate limit for the whole API, not one an address" do
    keys = []
    stub_method(Rails.cache, :increment, ->(key, *, **) { keys << key; 1 }) do
      get "/api/v1/me", headers: bearer
      get "/api/v1/organization", headers: bearer
    end
    assert_equal 1, keys.uniq.size, keys.inspect
  end

  test "using a token notes it" do
    get "/api/v1/me", headers: bearer
    assert_not_nil @token.reload.last_used_at
  end
end
