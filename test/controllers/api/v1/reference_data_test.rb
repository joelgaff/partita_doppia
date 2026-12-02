require "test_helper"

# The small lists documents point at: tax rates, tracking, bank accounts.
class Api::V1::ReferenceDataTest < ApiTestCase
  setup do
    @tax_owed = Plutus::Liability.create!(tenant: @org, name: "Sales tax", code: "820")
    @gst      = @org.tax_rates.create!(name: "GST", rate: "0.1", xero_tax_type: "OUTPUT", liability_account: @tax_owed)
    @klass    = @org.tracking_categories.create!(name: "Class", options_attributes: [ { name: "North" }, { name: "South" } ])
    @klass.options.find_by!(name: "South").update!(active: false)
    @bank     = create_bank_account(@org, name: "Checking", code: "090")
    @bank.update!(institution: "First Bank", last_four: "1234", statement_balance: "150.5", statement_balance_at: Time.utc(2026, 4, 1),
                  feed_account_id: "ACT-secret-feed-id", feed_name: "Everyday")
    @card     = create_bank_account(@org, name: "Card", code: "091", kind: "credit_card")
    @card.archive!
    @org.create_bank_feed!(access_url: "https://user:secret@bridge.example.test/simplefin") if @org.bank_feed.nil?
  end

  test "tax rates" do
    api_get "/tax_rates"
    assert_equal [ { "id" => @gst.id, "name" => "GST", "rate" => "0.1000", "xero_tax_type" => "OUTPUT",
                     "liability_account_id" => @tax_owed.id, "asset_account_id" => nil } ],
                 json.map { |r| r.except("created_at", "updated_at") }
    api_get "/tax_rates/#{@gst.id}"
    assert_equal "GST", json["name"]
  end

  test "tracking categories carry their options" do
    api_get "/tracking_categories"
    category = json.sole
    assert_equal [ @klass.id, "Class", true ], category.values_at("id", "name", "active")
    assert_equal [ [ "North", true ], [ "South", false ] ], category["options"].map { |o| o.values_at("name", "active") }
    assert_equal @klass.options.first.id, category["options"].first["id"]

    api_get "/tracking_categories/#{@klass.id}"
    assert_equal "Class", json["name"]
  end

  test "bank accounts: what they are and where they stand, never how the feed is reached" do
    api_get "/bank_accounts"

    assert_equal [ "Checking", "Card" ], names
    checking = json.first
    assert_equal [ @bank.id, "090", "checking", "First Bank", "1234", false, @bank.account_id, "150.50", true ],
                 checking.values_at("id", "code", "kind", "institution", "last_four", "archived", "account_id", "statement_balance", "fed")
    assert_equal "2026-04-01T00:00:00.000Z", checking["statement_balance_at"]
    assert_equal [ "credit_card", true, false ], json.second.values_at("kind", "archived", "fed")
    assert_no_match(/secret|simplefin|feed_account_id|access_url/, response.body)

    api_get "/bank_accounts", archived: "false"
    assert_equal [ "Checking" ], names
  end

  test "a bank account alone adds its balance in the books" do
    create_expense(@org, vendor: "Landlord", amount: 40, category: Plutus::Expense.create!(tenant: @org, name: "Rent"), bank_account: @bank)
    api_get "/bank_accounts/#{@bank.id}"
    assert_equal "-40.00", json["balance"]
  end

  test "none of it is served from another organization" do
    theirs = stranger_org.tax_rates.create!(name: "VAT", rate: "0.2")
    api_get "/tax_rates/#{theirs.id}"
    assert_response :not_found
  end
end
