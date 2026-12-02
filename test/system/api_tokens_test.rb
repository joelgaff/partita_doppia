require "application_system_test_case"

# In a real browser: the new token arrives without leaving the page, works
# against the API, and stops working once revoked.
class ApiTokensSystemTest < ApplicationSystemTestCase
  setup do
    @org = organizations(:one)
    sign_in_as_launchpad_user(@org)
  end

  def api_status(token)
    uri = URI.join(page.server_url, "/api/v1/me")
    Net::HTTP.start(uri.host, uri.port) { |http| http.get(uri.path, "Authorization" => "Bearer #{token}") }.code
  end

  test "make a token, use it, revoke it" do
    visit "/settings/api_tokens"
    assert_text "No tokens yet."

    fill_in "Name", with: "Laptop"
    click_button "Make token"

    assert_text "Copy it now."
    token = find("[data-api-token]")["data-api-token"]
    assert_equal "/settings/api_tokens", page.current_path
    assert_equal "200", api_status(token)
    assert_empty page.driver.browser.logs.get(:browser).map(&:message).grep(/Content Security Policy/i)

    accept_confirm { click_button "Revoke" }
    assert_text "Laptop revoked."
    assert_no_selector "[data-api-token]"
    assert_equal "401", api_status(token)
  end

  test "the page fits a phone" do
    ApiToken.issue!(user: users(:one), name: "A token with a fairly long name")
    on_phone
    visit "/settings/api_tokens"
    assert_fits_viewport
  end
end
