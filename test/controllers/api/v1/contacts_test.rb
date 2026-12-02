require "test_helper"

class Api::V1::ContactsTest < ApiTestCase
  setup do
    @acme   = @org.contacts.create!(name: "Acme Widgets", kind: "customer", email: "billing@acme.example", phone: "555-0100",
                                    address: "1 Main St", city: "Springfield", region: "IL", postal_code: "62701", country: "US",
                                    account_number: "C-1", tax_number: "TX-9", notes: "Net 30", first_name: "Wile", last_name: "Coyote")
    @hetzner = @org.contacts.create!(name: "Hetzner", kind: "vendor")
    @both    = @org.contacts.create!(name: "Birch Co", kind: "both")
    stranger_org.contacts.create!(name: "Not Ours", kind: "customer")
  end

  test "index: the organization's contacts by name, each in full" do
    api_get "/contacts"

    assert_response :success
    assert_equal [ "Acme Widgets", "Birch Co", "Hetzner" ], names
    acme = json.first
    assert_equal @acme.id, acme["id"]
    assert_equal %w[account_number address city country created_at email first_name id kind last_name name notes phone postal_code region tax_number updated_at], acme.keys.sort
    assert_equal [ "customer", "billing@acme.example", "Springfield", "TX-9" ], acme.values_at("kind", "email", "city", "tax_number")
    assert_equal @acme.updated_at.iso8601(3), acme["updated_at"]
  end

  test "index narrows by kind, as the pages do: a contact on both sides is on each" do
    api_get "/contacts", kind: "customer"
    assert_equal [ "Acme Widgets", "Birch Co" ], names
    api_get "/contacts", kind: "vendor"
    assert_equal [ "Birch Co", "Hetzner" ], names
  end

  test "index searches name, email and phone with q" do
    api_get "/contacts", q: "acme"
    assert_equal [ "Acme Widgets" ], names
    api_get "/contacts", q: "555-01"
    assert_equal [ "Acme Widgets" ], names
  end

  test "index: only what changed since a time" do
    @hetzner.update_columns(updated_at: Time.utc(2026, 1, 1))
    @acme.update_columns(updated_at: Time.utc(2026, 6, 1))
    @both.update_columns(updated_at: Time.utc(2026, 6, 2))

    api_get "/contacts", updated_since: "2026-05-01T00:00:00Z"
    assert_equal [ "Acme Widgets", "Birch Co" ], names
  end

  test "a parameter that can't be read is refused, not ignored" do
    api_get "/contacts", updated_since: "yesterday-ish"
    assert_response :bad_request
    assert_equal "invalid_parameter", json.dig("error", "code")
    assert_match(/updated_since/, json.dig("error", "message"))

    api_get "/contacts", kind: "enemy"
    assert_response :bad_request
    assert_match(/kind/, json.dig("error", "message"))
  end

  test "index comes a page at a time, with the total and where the next page is" do
    api_get "/contacts", per_page: 2

    assert_equal [ "Acme Widgets", "Birch Co" ], names
    assert_equal "3", response.headers["X-Total-Count"]
    next_link = response.headers["Link"][/<([^>]+)>; rel="next"/, 1]
    assert_equal "/api/v1/contacts", URI(next_link).path
    assert_equal({ "page" => "2", "per_page" => "2" }, Rack::Utils.parse_query(URI(next_link).query))

    api_get "/contacts", per_page: 2, page: 2
    assert_equal [ "Hetzner" ], names
    assert_no_match(/rel="next"/, response.headers["Link"].to_s)
    assert_match(/rel="prev"/, response.headers["Link"])
  end

  test "the next link keeps the filters" do
    api_get "/contacts", per_page: 1, kind: "customer"
    assert_equal({ "kind" => "customer", "page" => "2", "per_page" => "1" },
                 Rack::Utils.parse_query(URI(response.headers["Link"][/<([^>]+)>; rel="next"/, 1]).query))
  end

  test "a page is 50 unless asked, and never more than 200" do
    60.times { |i| @org.contacts.create!(name: format("Zed %03d", i)) }
    api_get "/contacts"
    assert_equal 50, json.size
    api_get "/contacts", per_page: 5000
    assert_equal 63, json.size
    250.times { |i| @org.contacts.create!(name: format("Yak %03d", i)) }
    api_get "/contacts", per_page: 5000
    assert_equal 200, json.size
  end

  test "show: one contact, and never another organization's" do
    api_get "/contacts/#{@acme.id}"
    assert_response :success
    assert_equal "Acme Widgets", json["name"]

    api_get "/contacts/#{Contact.find_by!(name: 'Not Ours').id}"
    assert_response :not_found
    assert_equal "not_found", json.dig("error", "code")
  end
end
