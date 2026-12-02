require "test_helper"

# Every report in the catalogue, as the table the page, the CSV and the PDF draw from.
class Api::V1::ReportsTest < ApiTestCase
  setup do
    travel_to Date.new(2026, 4, 30)
    @klass = @org.tracking_categories.create!(name: "Class", options_attributes: [ { name: "North" }, { name: "South" } ])
    @north = @klass.options.find_by!(name: "North")
    @bank    = create_bank_account(@org, name: "Bank", code: "100")
    @ar      = Plutus::Asset.create!(tenant: @org, name: "AR", code: "120")
    @ap      = Plutus::Liability.create!(tenant: @org, name: "AP", code: "300")
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "200")
    @hosting = Plutus::Expense.create!(tenant: @org, name: "Hosting", code: "400")
    @org.settings.update!(receivable_account: @ar, payable_account: @ap, bank_account: @bank)
    @acme = @org.contacts.create!(name: "Acme", kind: "customer")
    @inv = @org.documents.create!(date: Date.new(2026, 3, 5), contact: @acme, documentable: Invoice.new(client_name: "Acme", due_date: Date.new(2026, 3, 20), receivable_account: @ar),
      line_items_attributes: [ { description: "x", quantity: 1, unit_amount: 1000, account_id: @sales.id, tracking_option_ids: [ @north.id ] } ])
    create_invoice(@org, client_name: "Birch", amount: 250, receivable: @ar, revenue: @sales, date: Date.new(2026, 3, 25), due_date: Date.new(2026, 4, 24))
    @bill = create_bill(@org, vendor: "Hostco", amount: 80, category: @hosting, payable: @ap, date: Date.new(2026, 3, 8))
    @payment = @inv.payments.create!(organization: @org, amount: 400, paid_on: Date.new(2026, 3, 15), bank_account: @bank)
  end

  def rows(kind = nil) = json["rows"].select { |r| kind.nil? || r["kind"] == kind }
  def row(label)       = json["rows"].find { |r| r["cells"].include?(label) }
  def labels           = json["columns"].map { |c| c["label"] }

  # What each report that is about something needs to be told.
  def subject_for(key)
    { "account_summary" => { account_id: @ar.id }, "profit_and_loss_by_tracking" => { tracking_category_id: @klass.id },
      "tracking_summary" => { tracking_category_id: @klass.id }, "bank_reconciliation" => { bank_account_id: @bank.id },
      "contact_transactions" => { contact_id: @acme.id } }.fetch(key, {})
  end

  test "index: the catalogue, saying what each report takes" do
    api_get "/reports"

    assert_response :success
    assert_equal Reports::Catalog::ENTRIES.map(&:key) - [ "budgets" ], json.map { |r| r["key"] }
    pl = json.find { |r| r["key"] == "profit_and_loss" }
    assert_equal [ "Profit and loss", false, nil ], pl.values_at("title", "point_in_time", "requires")
    assert_match(/Income less expenses/, pl["description"])
    assert_includes pl["options"], "basis"
    assert_includes pl["options"], "compare_count"
    assert_equal true, json.find { |r| r["key"] == "balance_sheet" }["point_in_time"]
    assert_equal "account_id", json.find { |r| r["key"] == "account_summary" }["requires"]
    assert_equal "tracking_category_id", json.find { |r| r["key"] == "tracking_summary" }["requires"]
    assert_equal "bank_account_id", json.find { |r| r["key"] == "bank_reconciliation" }["requires"]
    assert_equal "contact_id", json.find { |r| r["key"] == "contact_transactions" }["requires"]
  end

  test "trial balance: title, columns and rows, money as decimal strings" do
    api_get "/reports/trial_balance", as_of: "2026-03-31"

    assert_response :success
    assert_equal [ "trial_balance", "Trial balance", "As at Mar 31, 2026" ], json.values_at("key", "title", "subtitle")
    assert_equal [ %w[Code text], %w[Account text], %w[Type text], %w[Debit money], %w[Credit money] ], json["columns"].map { |c| c.values_at("label", "type") }
    assert_equal({ "kind" => "row", "cells" => [ "120", "AR", "Asset", "850.00", nil ], "account_id" => @ar.id }, row("AR"))
    assert_equal({ "kind" => "total", "cells" => [ nil, "Totals", nil, "1330.00", "1330.00" ] }, rows("total").sole)
    assert_equal({ "to" => "2026-03-31" }, json["options"])
  end

  test "profit and loss: a period, and the options it ran with" do
    api_get "/reports/profit_and_loss", from: "2026-03-01", to: "2026-03-31", compare_count: 1, show_codes: 0

    assert_equal "Mar 2026", json["subtitle"].split(" · ").first
    assert_equal 4, labels.size, labels.inspect   # account, March, February, variance
    assert_equal "1250.00", row("Sales")["cells"][1]
    assert_equal "1170.00", row("Net income")["cells"][1]
    assert_equal({ "from" => "2026-03-01", "to" => "2026-03-31", "compare_count" => "1", "show_codes" => "0" }, json["options"])
  end

  test "a preset is a period by name; cash basis is an option" do
    api_get "/reports/profit_and_loss", preset: "last_month", basis: "cash"

    assert_match(/Mar 2026 · Cash basis/, json["subtitle"])
    assert_equal "400.00", row("Sales")["cells"].compact.last
    assert_equal({ "preset" => "last_month", "basis" => "cash" }, json["options"])
  end

  test "a row that is one transaction says which" do
    api_get "/reports/general_ledger", account_id: @ar.id, from: "2026-03-01", to: "2026-03-31"

    assert_equal "Account transactions", json["title"]
    dates = rows("row").map { |r| r["cells"].first }
    assert_equal %w[2026-03-05 2026-03-15 2026-03-25], dates, "a date is ISO"
    assert_equal [ { "type" => "invoice", "id" => @inv.id }, { "type" => "payment", "id" => @payment.id } ], rows("row").first(2).map { |r| r["record"] }
  end

  test "general ledger without an account is every account's" do
    api_get "/reports/general_ledger", from: "2026-03-01", to: "2026-03-31"
    assert_response :success
    assert_operator rows("section").size, :>=, 4
  end

  test "a report about something must be told what" do
    api_get "/reports/account_summary"
    assert_response :bad_request
    assert_equal "invalid_parameter", json.dig("error", "code")
    assert_match(/account_id/, json.dig("error", "message"))

    api_get "/reports/account_summary", account_id: 0
    assert_response :not_found

    api_get "/reports/account_summary", account_id: @ar.id
    assert_response :success
    assert_match(/AR/, json["subtitle"])
  end

  test "profit and loss by tracking: a column an option" do
    api_get "/reports/profit_and_loss_by_tracking", tracking_category_id: @klass.id, from: "2026-03-01", to: "2026-03-31"
    assert_equal [ "Code", "Account", "North", "South", "Unassigned", "Total" ], labels
    assert_equal [ "200", "Sales", "1000.00", "0.00", "250.00", "1250.00" ], row("Sales")["cells"]
  end

  test "the registers and the activity reports each know their side" do
    api_get "/reports/invoice_register", from: "2026-03-01", to: "2026-03-31"
    assert_equal 2, rows("row").size
    api_get "/reports/bill_register", from: "2026-03-01", to: "2026-03-31"
    assert_equal [ { "type" => "bill", "id" => @bill.id } ], rows("row").map { |r| r["record"] }
    api_get "/reports/customer_activity", from: "2026-03-01", to: "2026-03-31"
    assert row("Acme")
    api_get "/reports/supplier_activity", from: "2026-03-01", to: "2026-03-31"
    assert row("Hostco")
    assert_nil row("Acme")
  end

  test "contact transactions is about one contact" do
    api_get "/reports/contact_transactions", contact_id: @acme.id, from: "2026-03-01", to: "2026-03-31"
    assert_response :success
    assert_match(/Acme/, json["subtitle"])
  end

  test "dates and presets that can't be read are refused" do
    api_get "/reports/profit_and_loss", from: "March"
    assert_response :bad_request
    assert_match(/from/, json.dig("error", "message"))
    api_get "/reports/profit_and_loss", preset: "last_decade"
    assert_response :bad_request
    assert_match(/preset/, json.dig("error", "message"))
    api_get "/reports/balance_sheet", as_of: "31/03/2026"
    assert_response :bad_request
  end

  test "a report that isn't in the catalogue: 404" do
    api_get "/reports/horoscope"
    assert_response :not_found
    api_get "/reports/budgets"
    assert_response :not_found, "the budget manager is a page, not a report"
  end

  test "a budget report with no budget says so" do
    api_get "/reports/budget_variance"
    assert_response :bad_request
    assert_match(/budget/i, json.dig("error", "message"))

    budget = @org.budgets.create!(name: "Overall")
    budget.lines.create!(account: @sales, month: Date.new(2026, 3, 1), amount: 2000)
    api_get "/reports/budget_variance", budget_id: budget.id, from: "2026-03-01", to: "2026-03-31"
    assert_response :success
    assert_includes row("Sales")["cells"], "2000.00"
  end

  test "every report in the catalogue answers, given what it is about" do
    @org.budgets.create!(name: "Overall").lines.create!(account: @sales, month: Date.new(2026, 3, 1), amount: 2000)
    Reports::Catalog.savable.each do |entry|
      api_get "/reports/#{entry.key}", **subject_for(entry.key)
      assert_response :success, "#{entry.key}: #{response.body.first(200)}"
      assert_equal entry.key, json["key"]
      assert json["title"].present?, entry.key
      assert json["columns"].all? { |c| c["type"].in?(%w[text money percent]) }, entry.key
      assert json["rows"].all? { |r| r["cells"].size == json["columns"].size }, entry.key
      assert json["rows"].flat_map { |r| r["cells"] }.all? { |c| c.nil? || c.is_a?(String) }, "#{entry.key}: every cell is text or null"
    end
  end

  test "a saved report runs with its settings, name and layout" do
    saved = @org.saved_reports.create!(name: "March on cash", report_type: "profit_and_loss",
                                       options: { "from" => "2026-03-01", "to" => "2026-03-31", "basis" => "cash" }, hidden_sections: [ "Expenses" ])
    api_get "/saved_reports/#{saved.id}/report"

    assert_response :success
    assert_equal [ "profit_and_loss", "March on cash" ], json.values_at("key", "title")
    assert_match(/Cash basis/, json["subtitle"])
    assert_nil row("Expenses")
    assert row("Income")
    assert_equal saved.id, json["saved_report_id"]
  end

  test "saved reports are listed and shown" do
    saved = @org.saved_reports.create!(name: "March on cash", report_type: "profit_and_loss", favorite: true, options: { "basis" => "cash" })
    api_get "/saved_reports"
    assert_equal [ { "id" => saved.id, "name" => "March on cash", "report_type" => "profit_and_loss", "favorite" => true,
                     "options" => { "basis" => "cash" }, "hidden_sections" => [] } ], json.map { |s| s.except("created_at", "updated_at") }
    api_get "/saved_reports/#{saved.id}"
    assert_equal "March on cash", json["name"]
  end

  test "budgets: listed, and one with a figure for each account and month" do
    budget = @org.budgets.create!(name: "North 2026", tracking_option: @north)
    budget.lines.create!(account: @sales, month: Date.new(2026, 3, 1), amount: 2000)
    budget.lines.create!(account: @hosting, month: Date.new(2026, 4, 1), amount: 90.5)

    api_get "/budgets"
    assert_equal [ { "id" => budget.id, "name" => "North 2026", "tracking_option_id" => @north.id, "first_month" => "2026-03-01", "last_month" => "2026-04-01" } ],
                 json.map { |b| b.except("created_at", "updated_at") }
    api_get "/budgets/#{budget.id}"
    assert_equal [ { "account_id" => @sales.id, "month" => "2026-03-01", "amount" => "2000.00" }, { "account_id" => @hosting.id, "month" => "2026-04-01", "amount" => "90.50" } ],
                 json["lines"]
  end

  test "cash projection: where the bank balance is heading" do
    api_get "/reports/cash_projection", days: 30

    assert_response :success
    assert_equal [ "cash_projection", 30, "2026-04-30", "2026-05-30", "400.00" ], json.values_at("key", "days", "today", "horizon", "starting_balance")
    assert_equal [ "850.00", "80.00", "1170.00" ], json.values_at("owed_to_you", "to_pay", "ending_balance")
    assert_equal 3, json["items"].size
    item = json["items"].find { |i| i["document"] == { "type" => "bill", "id" => @bill.id } }
    assert_equal "-80.00", item["amount"]
    assert_match(/\A\d{4}-\d\d-\d\d\z/, item["date"])
  end
end
