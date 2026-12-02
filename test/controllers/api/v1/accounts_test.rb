require "test_helper"

class Api::V1::AccountsTest < ApiTestCase
  setup do
    @bank  = create_bank_account(@org, name: "Checking", code: "090")
    @sales = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "200", description: "What we sell")
    @rent  = Plutus::Expense.create!(tenant: @org, name: "Rent", code: "400")
    @old   = Plutus::Expense.create!(tenant: @org, name: "Old costs", code: "499", archived_at: Time.utc(2026, 1, 1))
    Plutus::Revenue.create!(tenant: stranger_org, name: "Not ours", code: "200")
    create_expense(@org, vendor: "Landlord", amount: 900, category: @rent, bank_account: @bank, date: Date.new(2026, 3, 1))
  end

  test "index: the chart by code" do
    api_get "/accounts"

    assert_response :success
    assert_equal [ "Checking", "Sales", "Rent", "Old costs" ], names
    sales = json.second
    assert_equal %w[archived bank_account_id code created_at description id name report_section type updated_at], sales.keys.sort
    assert_equal [ @sales.id, "200", "revenue", "income", "What we sell", false, nil ],
                 sales.values_at("id", "code", "type", "report_section", "description", "archived", "bank_account_id")
    assert_equal [ "asset", @bank.id ], json.first.values_at("type", "bank_account_id")
  end

  test "index narrows by type, by archived and by q" do
    api_get "/accounts", type: "expense"
    assert_equal [ "Rent", "Old costs" ], names
    api_get "/accounts", type: "expense", archived: "false"
    assert_equal [ "Rent" ], names
    api_get "/accounts", archived: "true"
    assert_equal [ "Old costs" ], names
    api_get "/accounts", q: "sell"
    assert_equal [ "Sales" ], names

    api_get "/accounts", type: "imaginary"
    assert_response :bad_request
  end

  test "show adds the balance, as a decimal string" do
    api_get "/accounts/#{@rent.id}"
    assert_equal "900.00", json["balance"]
    api_get "/accounts/#{@bank.account.id}"
    assert_equal "-900.00", json["balance"]
  end

  test "show never serves another organization's account" do
    api_get "/accounts/#{Plutus::Account.find_by!(name: 'Not ours').id}"
    assert_response :not_found
  end
end
