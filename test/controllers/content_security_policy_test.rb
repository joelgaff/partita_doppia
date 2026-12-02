require "test_helper"

# The policy every page is served under: scripts only from here and only the
# ones the page names, nothing embedded, forms only to here and the sign-in hub.
class ContentSecurityPolicyTest < ActionDispatch::IntegrationTest
  def policy = response.headers["Content-Security-Policy"].to_s.split(";").map(&:strip).to_h { |d| d.split(" ", 2) }

  test "a signed-in page allows its own scripts by nonce and nothing inline or from elsewhere" do
    sign_in_as_launchpad_user(organizations(:one))
    get reports_path
    assert_response :success
    assert_match(/\A'self' /, policy["script-src"])
    assert_match(/'nonce-[\w+\/=-]+'/, policy["script-src"])
    assert_no_match(/unsafe-inline|unsafe-eval|https:/, policy["script-src"])
    nonce = policy["script-src"][/'nonce-([^']+)'/, 1]
    assert_select "script[nonce=?]", nonce, minimum: 1
    assert_select "script:not([nonce])", 0
    assert_select "meta[name=csp-nonce][content=?]", nonce
    assert_equal "'none'", policy["object-src"]
    assert_equal "'self'", policy["base-uri"]
    assert_equal "'none'", policy["frame-ancestors"]
    assert_match(/\A'self'/, policy["form-action"])
    assert_includes policy["style-src"], "https://fonts.googleapis.com"
    assert_includes policy["font-src"], "https://fonts.gstatic.com"
  end

  test "the Print buttons are the one inline handler allowed, by its hash" do
    hash = Base64.strict_encode64(Digest::SHA256.digest("window.print()"))
    sign_in_as_launchpad_user(organizations(:one))
    get reports_path
    assert_includes policy["script-src"], "'sha256-#{hash}'"
    inline = Dir[Rails.root.join("app/views/**/*.erb")].flat_map { |f| File.read(f).scan(/\son[a-z]+="([^"]*)"/).flatten }
    assert_equal [ "window.print()" ], inline.uniq, "any other inline handler would be blocked: use a Stimulus action"
  end

  test "a new nonce is made for every response" do
    sign_in_as_launchpad_user(organizations(:one))
    nonces = 2.times.map { get reports_path; policy["script-src"][/'nonce-([^']+)'/, 1] }
    assert_equal 2, nonces.uniq.size
  end

  test "signing out posts to the hub, so forms may go there" do
    sign_in_as_launchpad_user(organizations(:one))
    get reports_path
    assert_includes policy["form-action"], Auth.launchpad_base_url
  end
end
