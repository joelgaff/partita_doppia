require "test_helper"

# What the security review tried: input meant to cost a lot or to break something
# is a 400 with a reason, never a 500 and never a long wait.
class Api::V1::HostileInputTest < ApiTestCase
  setup do
    @bank  = create_bank_account(@org, name: "Bank", code: "100")
    @ar    = Plutus::Asset.create!(tenant: @org, name: "AR", code: "120")
    @sales = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "200")
    @tax   = @org.tax_rates.create!(name: "GST", rate: "0.1", liability_account: Plutus::Liability.create!(tenant: @org, name: "Tax"))
    @org.settings.update!(receivable_account: @ar, bank_account: @bank)
  end

  def refused!(message)
    assert_response :bad_request, "#{message}: #{response.body.first(150)}"
    assert_equal "invalid_parameter", json.dig("error", "code"), message
  end

  test "a parameter sent as a list or a hash where one value is meant is refused" do
    [ [ "/contacts", { page: [ "1" ] } ], [ "/contacts", { per_page: { a: "1" } } ], [ "/invoices", { number: { a: "1" } } ],
      [ "/history", { subject_type: { a: "1" } } ], [ "/reports/general_ledger", { account_id: [ @ar.id, @sales.id ] } ],
      [ "/reports/account_summary", { account_id: [ @ar.id ] } ], [ "/reports/cash_projection", { bank_account_ids: { a: "1" } } ],
      [ "/payments", { document_id: [ "1" ] } ] ].each do |path, params|
      api_get path, **params
      refused! "#{path} #{params}"
    end
  end

  test "the lists a report does take still work" do
    api_get "/reports/profit_and_loss", account_ids: [ @sales.id ], tracking_option_ids: [ "none:1" ]
    assert_response :success
    api_get "/reports/cash_projection", bank_account_ids: [ @bank.id ]
    assert_response :success
  end

  test "a page number beyond reason is refused; a per_page out of range is brought in" do
    api_get "/contacts", page: "99999999999999999999999"
    refused! "huge page"
    api_get "/contacts", per_page: "-5"
    assert_response :success
  end

  test "a report can't be made thousands of columns wide" do
    api_get "/reports/profit_and_loss", from: "2020-01-01", to: "2026-12-31", split: "month"
    refused! "84 months"
    assert_match(/split/, json.dig("error", "message"))

    api_get "/reports/profit_and_loss", from: "2024-01-01", to: "2026-12-31", split: "month"
    assert_response :success
    assert_operator json["columns"].size, :>=, 36

    api_get "/reports/profit_and_loss", from: "2026-01-01", to: "2026-12-31", split: "fortnight"
    refused! "a split that isn't one"
  end

  test "a report can't span centuries" do
    api_get "/reports/journal_report", from: "1900-01-01", to: "2099-12-31"
    refused! "two centuries"
    assert_match(/years/, json.dig("error", "message"))
    api_get "/reports/journal_report", from: "2017-01-01", to: "2026-12-31"
    assert_response :success
  end

  test "an id in the query string does not swap the report for a saved one" do
    saved = @org.saved_reports.create!(name: "Mine", report_type: "trial_balance", options: {})
    api_get "/reports/balance_sheet", id: saved.id
    assert_equal [ "balance_sheet", "Balance sheet" ], json.values_at("key", "title")
  end

  test "an invoice whose link has expired is not shared" do
    invoice = create_invoice(@org, client_name: "Acme", amount: 10, receivable: @ar, revenue: @sales, state: "approved")
    invoice.start_sharing!
    api_get "/invoices/#{invoice.id}"
    assert_equal true, json["shared"]

    travel DocumentShare::LIFETIME + 1.day
    api_get "/invoices/#{invoice.id}"
    assert_equal false, json["shared"]
  end

  def queries(&block)
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name].in?(%w[SCHEMA TRANSACTION]) }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &block)
    count
  end

  def taxed_invoice(number)
    @org.documents.create!(date: Date.current, state: "approved", documentable: Invoice.new(client_name: "Acme #{number}", due_date: Date.current + 30, receivable_account: @ar),
      line_items_attributes: [ { description: "Work", quantity: 1, unit_amount: 100, account_id: @sales.id, tax_rate_id: @tax.id } ])
  end

  test "taxed lines and budgets cost no more queries the more there are" do
    2.times { |i| taxed_invoice(i) }
    2.times { |i| @org.budgets.create!(name: "Budget #{i}").lines.create!(account: @sales, month: Date.new(2026, 1, 1), amount: 1) }
    few_invoices, few_budgets = queries { api_get "/invoices" }, queries { api_get "/budgets" }

    6.times { |i| taxed_invoice(i + 2) }
    6.times { |i| @org.budgets.create!(name: "Budget #{i + 2}").lines.create!(account: @sales, month: Date.new(2026, 2, 1), amount: 1) }
    assert_operator queries { api_get "/invoices" }, :<=, few_invoices + 1
    assert_operator queries { api_get "/budgets" }, :<=, few_budgets + 1
    assert_equal [ "2026-02-01", "2026-02-01" ], json.last.values_at("first_month", "last_month")
  end
end
