require "test_helper"
require "csv"

# The parts every report page shares: the toolbar, the report body in a frame,
# links from figures to their transactions, and export.
class ReportPagesTest < ActionDispatch::IntegrationTest
  include ActionView::RecordIdentifier

  setup do
    @org = organizations(:one)
    sign_in_as_launchpad_user(@org)
    Current.organization = @org
    @klass = @org.tracking_categories.create!(name: "Class", options_attributes: [ { name: "North" }, { name: "South" } ])
    @north = @klass.options.find_by!(name: "North")
    @bank    = create_bank_account(@org, name: "Bank")
    @ar      = Plutus::Asset.create!(tenant: @org, name: "AR", code: "120")
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "200")
    @hosting = Plutus::Expense.create!(tenant: @org, name: "Hosting", code: "400")
    @org.documents.create!(date: Date.new(2026, 3, 5), documentable: Invoice.new(client_name: "Acme", due_date: Date.new(2026, 4, 4), receivable_account: @ar),
      line_items_attributes: [ { description: "x", quantity: 1, unit_amount: 1000, account_id: @sales.id, tracking_option_ids: [ @north.id ] } ])
    create_invoice(@org, client_name: "Acme", amount: 400, receivable: @ar, revenue: @sales, date: Date.new(2026, 2, 10))
    create_expense(@org, vendor: "Hostco", amount: 300.5, category: @hosting, bank_account: @bank, date: Date.new(2026, 3, 12))
    Current.reset
  end

  def frame = "turbo-frame##{dom_id(@org, :report)}"
  def march = { from: "2026-03-01", to: "2026-03-31" }

  test "the P&L page has a toolbar that redraws the report in its frame" do
    get reports_profit_and_loss_path(march)
    assert_response :success
    assert_select "form.report-toolbar[action=?][method=get][data-turbo-frame=?][data-turbo-action=advance]",
                  reports_profit_and_loss_path, dom_id(@org, :report) do
      assert_select "select[name=preset] option", text: "This financial year"
      assert_select "select[name=preset] option[selected][value='']", text: "Custom dates"
      assert_select "input[type=date][name=from][value='2026-03-01']"
      assert_select "input[type=date][name=to][value='2026-03-31']"
      assert_select "select[name=compare_count] option[value='11']"
      assert_select "select[name=compare_unit] option[value=quarter]"
      assert_select "select[name=split] option[value=month]"
      assert_select "select[name='tracking_option_ids[]'] option[value=?]", @north.id.to_s, text: "North"
      assert_select "input[type=checkbox][name=show_codes][checked]"
      assert_select "input[type=checkbox][name=percent_of_income]:not([checked])"
      assert_select "input[type=submit][value=Update]"
    end
  end

  test "the P&L switches between accrual and cash basis, and says which it is on" do
    @org.documents.invoices.find_by!(date: Date.new(2026, 2, 10)).payments.create!(organization: @org, amount: 150, paid_on: Date.new(2026, 3, 9), bank_account: @bank)

    get reports_profit_and_loss_path(march)
    assert_select "form.report-toolbar select[name=basis]" do
      assert_select "option[value=accrual][selected]", text: "Accrual"
      assert_select "option[value=cash]", text: "Cash"
    end
    assert_select "#{frame} .report-head", text: /Accrual basis/
    assert_select "#{frame} tr.grand-total td", text: "$699.50"

    get reports_profit_and_loss_path(march.merge(basis: "cash"))
    assert_select "form.report-toolbar select[name=basis] option[value=cash][selected]"
    assert_select "#{frame} .report-head", text: /Cash basis/
    assert_select "#{frame} tr.grand-total td", text: "-$150.50"
    assert_select "#{frame} a[href*='basis=cash']", text: "CSV"
    assert_select "#{frame} a[href*=general_ledger]", false, "the ledger is accrual: a cash figure wouldn't add up to what it lists"

    get reports_profit_and_loss_path(march.merge(basis: "cash", format: :csv))
    assert_match(/profit-and-loss-mar-2026-cash-basis\.csv/, response.headers["Content-Disposition"])
    assert_equal "-150.50", CSV.parse(response.body).last.last
  end

  test "the P&L by tracking and the balance sheet take the basis switch too" do
    get reports_profit_and_loss_by_tracking_path(march.merge(tracking_category_id: @klass.id, basis: "cash"))
    assert_select "form.report-toolbar select[name=basis] option[value=cash][selected]"
    assert_select "#{frame} .report-head", text: /Cash basis/
    assert_select "p", text: /Net income on cash basis for the same period/

    get reports_balance_sheet_path(as_of: "2026-03-31", basis: "cash")
    assert_select "form.report-toolbar select[name=basis] option[value=cash][selected]"
    assert_select "#{frame} .report-head", text: /Cash basis/
  end

  test "a figure on a report filtered by tracking opens its transactions under the same filter" do
    get reports_profit_and_loss_path(march.merge(tracking_option_ids: [ @north.id ]))
    assert_select "#{frame} td.num a[href=?]", reports_general_ledger_path(account_id: @sales.id, from: "2026-03-01", to: "2026-03-31", tracking_option_ids: [ @north.id ]), text: "$1,000.00"
  end

  test "tracking has a Compare link for each category, a filter by the other one, and a summary" do
    year = @org.tracking_categories.create!(name: "Event Year", options_attributes: [ { name: "2026" } ])
    get reports_path
    assert_select "main a[href=?]", reports_profit_and_loss_by_tracking_path(tracking_category_id: @klass.id), text: "Compare Class"
    assert_select "main a[href=?]", reports_profit_and_loss_by_tracking_path(tracking_category_id: year.id), text: "Compare Event Year"
    assert_select "main a[href=?]", reports_tracking_summary_path

    get reports_profit_and_loss_by_tracking_path(march.merge(tracking_category_id: @klass.id))
    assert_select "form.report-toolbar select[name='tracking_option_ids[]'] option", text: "2026"
    assert_select "#{frame} td", text: "Total income"

    get reports_tracking_summary_path(march.merge(tracking_category_id: @klass.id))
    assert_select "title", text: /\ATracking summary/
    assert_select "#{frame} .report-head", text: /Tracking summary: Class/
    assert_select "#{frame} td", text: "North"
    assert_select "#{frame} tr.grand-total td.num", text: "$699.50"
    get reports_tracking_summary_path(march.merge(tracking_category_id: @klass.id, format: :csv))
    assert_equal [ "Class", "Income", "Expenses", "Net" ], CSV.parse(response.body).first
    assert SavedReport::TYPES.key?("tracking_summary")
  end

  test "the report body carries a header block and the table" do
    get reports_profit_and_loss_path(march)
    assert_select frame do
      assert_select ".report-head h2", text: "Profit and loss"
      assert_select ".report-head", text: /#{@org.name}/
      assert_select ".report-head", text: /Mar 2026/
      assert_select "table.report-table thead th", text: "Mar 2026"
      assert_select "tr.section td", text: "Income"
      assert_select "tr.subtotal td", text: "Total income"
      assert_select "tr.grand-total td.num", text: "$699.50"
    end
  end

  test "the short toolbar lists stay plain dropdowns, and the body says which dates it ran for" do
    get reports_profit_and_loss_path(preset: "last_month")
    assert_select "select[name=preset][data-no-combobox]"
    assert_select "select[name=compare_count][data-no-combobox]"
    # The toolbar sits outside the frame; its date fields follow these once a preset has rerun the report.
    last_month = Reports::Period.preset(:last_month)
    assert_select "#{frame} .report-head[data-from=?][data-to=?]", last_month.from.iso8601, last_month.to.iso8601
    assert_select "form.report-toolbar[data-action*='turbo:frame-load@document->report-options#ranFor']"
  end

  test "an opened report with nothing asked covers the year to date" do
    get reports_profit_and_loss_path
    assert_select "select[name=preset] option[selected][value=year_to_date]"
  end

  test "comparing adds a column per period and a variance" do
    get reports_profit_and_loss_path(march.merge(compare_count: "1"))
    assert_select "table.report-table thead th", text: "Feb 2026"
    assert_select "table.report-table thead th", text: "Variance"
    assert_select "select[name=compare_count] option[selected][value='1']"
  end

  test "settings change what the table shows" do
    get reports_profit_and_loss_path(march.merge(show_codes: "0", decimals: "0", percent_of_income: "1"))
    assert_select "table.report-table thead th", text: "Code", count: 0
    assert_select "tr.grand-total td.num", text: "$700"
    assert_select "tr.grand-total td.num", text: "70.0%"
  end

  test "a tracking filter narrows the figures" do
    get reports_profit_and_loss_path(from: "2026-01-01", to: "2026-03-31", tracking_option_ids: [ @north.id ])
    assert_select "tr.grand-total td.num", text: "$1,000.00"
    assert_select "select[name='tracking_option_ids[]'] option[selected][value=?]", @north.id.to_s
  end

  test "the page and the CSV show the same sections, in the same order" do
    freight = Plutus::Expense.create!(tenant: @org, name: "Freight", code: "310", xero_type: "DIRECT COSTS")
    Current.organization = @org
    create_expense(@org, vendor: "Carrier", amount: 100, category: freight, bank_account: @bank, date: Date.new(2026, 3, 14))
    Current.reset

    get reports_profit_and_loss_path(march)
    on_page = css_select("table.report-table tbody tr").map { |tr| tr.css("td")[1].text.strip }
    assert_equal [ "Income", "Sales", "Total income", "Cost of goods sold", "Freight", "Total cost of goods sold", "Gross profit",
                   "Expenses", "Hosting", "Total expenses", "Net income" ], on_page
    assert_select "tr.grand-total td", text: "Gross profit"

    get reports_profit_and_loss_path(march.merge(format: :csv))
    assert_equal on_page, CSV.parse(response.body).drop(1).map { |r| r[1] }
  end

  test "the tracking filter offers not assigned" do
    get reports_profit_and_loss_path(from: "2026-01-01", to: "2026-03-31", tracking_option_ids: [ "none:#{@klass.id}" ])
    assert_select "select[name='tracking_option_ids[]'] option[selected][value=?]", "none:#{@klass.id}", text: "Not assigned"
    assert_select "tr.grand-total td.num", text: "$99.50"   # February's 400 less the 300.50 expense; March's 1,000 is North's
  end

  test "a figure links to the account's ledger for that column's dates, out of the frame" do
    get reports_profit_and_loss_path(march.merge(compare_count: "1"))
    assert_select "td.num a[data-turbo-frame=_top][href=?]", reports_general_ledger_path(account_id: @sales.id, from: "2026-03-01", to: "2026-03-31"), text: "$1,000.00"
    assert_select "td.num a[href=?]", reports_general_ledger_path(account_id: @sales.id, from: "2026-02-01", to: "2026-02-28"), text: "$400.00"
    assert_select "tr.subtotal td.num a", 0
  end

  test "the export links carry the report's settings" do
    get reports_profit_and_loss_path(march.merge(compare_count: "1"))
    query = { "compare_count" => "1", "from" => "2026-03-01", "to" => "2026-03-31" }
    assert_select "a[href=?][data-turbo=false]", reports_profit_and_loss_path(query.merge(format: :csv)), text: "CSV"
  end

  test "in the app the export links hand the file to the share sheet" do
    get reports_profit_and_loss_path(march)
    %i[csv pdf].each do |format|
      path = reports_profit_and_loss_path("from" => "2026-03-01", "to" => "2026-03-31", format: format)
      assert_select "a[href=?][data-controller='bridge--share'][data-action='click->bridge--share#share'][data-bridge-url=?]", path, path
    end
  end

  test "the P&L answers CSV with the same figures" do
    get reports_profit_and_loss_path(march.merge(compare_count: "1", format: :csv))
    assert_response :success
    assert_equal "text/csv", response.media_type
    assert_match(/attachment; filename="profit-and-loss-mar-2026-accrual-basis\.csv"/, response.headers["Content-Disposition"])
    rows = CSV.parse(response.body)
    assert_equal [ "Code", "Account", "Mar 2026", "Feb 2026", "Variance" ], rows.first
    assert_equal [ "200", "Sales", "1000.00", "400.00", "600.00" ], rows.find { |r| r[1] == "Sales" }
    assert_equal [ nil, "Net income", "699.50", "400.00", "299.50" ], rows.last
  end

  test "the balance sheet takes a date, compares dates, and exports" do
    get reports_balance_sheet_path(as_of: "2026-03-31", compare_count: "1")
    assert_response :success
    assert_select "form.report-toolbar" do
      assert_select "input[type=date][name=to][value='2026-03-31']"
      assert_select "input[type=date][name=from]", 0
      assert_select "select[name=preset] option[value=last_month]", text: "End of last month"
      assert_select "select[name=split]", 0
      assert_select "select[name='tracking_option_ids[]']", 0
    end
    assert_select "#{frame} .report-head", text: /As of Mar 31, 2026/
    assert_select "table.report-table thead th", text: "Mar 31, 2026"
    assert_select "table.report-table thead th", text: "Feb 28, 2026"
    assert_select "tr.grand-total td", text: "Total liabilities and equity"
    assert_select ".notice", 0

    get reports_balance_sheet_path(as_of: "2026-03-31", format: :csv)
    rows = CSV.parse(response.body)
    assert_equal [ "Code", "Account", "Mar 31, 2026" ], rows.first
    assert_equal "1099.50", rows.find { |r| r[1] == "Total assets" }.last
    assert_equal "1099.50", rows.last.last
  end

  test "the trial balance is on the shared page and exports" do
    get reports_trial_balance_path(march)
    assert_select "form.report-toolbar[action=?]", reports_trial_balance_path do
      assert_select "select[name=compare_count]", 0
      assert_select "input[type=checkbox][name=show_codes]"
      assert_select "input[type=checkbox][name=percent_of_income]", 0
    end
    assert_select "#{frame} table.report-table tr.grand-total td.num", text: "$1,300.50", count: 2
    assert_select "#{frame} td.num a[href=?]", reports_general_ledger_path(account_id: @sales.id, from: "2026-03-01", to: "2026-03-31")

    get reports_trial_balance_path(march.merge(format: :csv))
    assert_equal [ "Code", "Account", "Type", "Opening", "Debit", "Credit", "Closing debit", "Closing credit" ], CSV.parse(response.body).first
    assert_match(/trial-balance-mar-2026\.csv/, response.headers["Content-Disposition"])

    get reports_trial_balance_path(to: "2026-03-31", format: :csv)
    assert_equal [ "Code", "Account", "Type", "Debit", "Credit" ], CSV.parse(response.body).first, "with no start date it is balances as at the date"
    assert_match(/trial-balance-as-at-mar-31-2026\.csv/, response.headers["Content-Disposition"])
    get reports_trial_balance_path
    assert_select "form.report-toolbar input[type=date][name=from]:not([value])"
  end

  test "the general ledger keeps its account through the toolbar and the export" do
    get reports_general_ledger_path(march.merge(account_id: @sales.id))
    assert_select "form.report-toolbar[action=?]", reports_general_ledger_path do
      assert_select "select[name=account_id] option[selected][value=?]", @sales.id.to_s
      assert_select "input[type=date][name=from][value='2026-03-01']"
    end
    assert_select "#{frame} .report-head", text: /200 Sales/
    assert_select "#{frame} table tbody tr td a", text: /Invoice/   # a posting still opens its document
    assert_select "#{frame} a[href=?]", reports_general_ledger_path(account_id: @sales.id, from: "2026-03-01", to: "2026-03-31", format: :csv), text: "CSV"

    get reports_general_ledger_path(march.merge(account_id: @sales.id, format: :csv))
    rows = CSV.parse(response.body)
    assert_equal [ "Date", "Source", "Description", "Reference", "Contact", "Debit", "Credit", "Balance" ], rows.first
    assert_equal [ "2026-03-05", "Invoice", "1000.00", "1400.00" ], rows[2].values_at(0, 1, 6, 7)   # February's 400 is the opening balance
    assert_equal "Closing balance", rows.last[2]

    get reports_general_ledger_path(march.merge(account_id: "all"))
    assert_select "select[name=account_id] option[selected][value=all]"
    assert_select "#{frame} tr.section td", text: "200 Sales"
    assert_select "#{frame} tr.section td", text: "400 Hosting"
    assert_select "#{frame} a[href=?]", reports_general_ledger_path(account_id: "all", from: "2026-03-01", to: "2026-03-31", format: :csv), text: "CSV"
    get "/reports/account_transactions", params: march.merge(account_id: @sales.id)
    assert_select "#{frame} .report-head", text: /200 Sales/
  end

  test "the agings are on the shared page and export" do
    get reports_accounts_receivable_aging_path(as_of: "2026-04-30")
    assert_select "form.report-toolbar input[type=date][name=to][value='2026-04-30']"
    assert_select "#{frame} .report-head h2", text: "Receivables aging"
    assert_select "#{frame} table.report-table thead th", text: "31-60"
    assert_select "#{frame} tr.grand-total td.num", text: "$1,400.00", count: 1

    get reports_accounts_receivable_aging_path(as_of: "2026-04-30", format: :csv)
    assert_equal [ "Acme", "400.00", "1000.00", nil, nil, nil, "1400.00" ], CSV.parse(response.body)[1]

    get reports_accounts_payable_aging_path
    assert_select "#{frame} .empty-state", text: /No outstanding vendor bills/
    get reports_accounts_payable_aging_path(format: :csv)
    assert_equal "Vendor", CSV.parse(response.body).first.first
  end

  test "P&L by tracking keeps its category through the toolbar and the export" do
    get reports_profit_and_loss_by_tracking_path(march.merge(tracking_category_id: @klass.id))
    assert_select "form.report-toolbar select[name=tracking_category_id] option[selected][value=?]", @klass.id.to_s
    assert_select "#{frame} .report-head h2", text: "Profit and loss by Class"
    assert_select "#{frame} table.report-table thead th", text: "Unassigned"
    assert_select "#{frame}", text: /Ledger net income for the same period/
    assert_select "#{frame} a[href=?]", reports_profit_and_loss_by_tracking_path(tracking_category_id: @klass.id, from: "2026-03-01", to: "2026-03-31", format: :csv)

    get reports_profit_and_loss_by_tracking_path(march.merge(tracking_category_id: @klass.id, format: :csv))
    assert_equal [ "Code", "Account", "North", "South", "Unassigned", "Total" ], CSV.parse(response.body).first
  end

  test "every report answers PDF, linked from the page with its settings" do
    get reports_profit_and_loss_path(march.merge(compare_count: "1"))
    assert_select "a[href=?][data-turbo=false]", reports_profit_and_loss_path("compare_count" => "1", "from" => "2026-03-01", "to" => "2026-03-31", format: :pdf), text: "PDF"

    [ reports_profit_and_loss_path(format: :pdf), reports_balance_sheet_path(format: :pdf), reports_trial_balance_path(format: :pdf),
      reports_general_ledger_path(format: :pdf, account_id: @sales.id), reports_accounts_receivable_aging_path(format: :pdf),
      reports_accounts_payable_aging_path(format: :pdf), reports_profit_and_loss_by_tracking_path(format: :pdf) ].each do |path|
      get path
      assert_response :success, path
      assert_equal "application/pdf", response.media_type, path
      assert response.body.start_with?("%PDF-"), path
      assert_match(/\Ainline; filename=".+\.pdf"/, response.headers["Content-Disposition"])
    end
  end

  test "an export with nothing to be about is not found, rather than an error" do
    Document.where(organization: @org).destroy_all
    @org.tracking_categories.destroy_all
    get reports_profit_and_loss_by_tracking_path(format: :csv)
    assert_response :not_found
    get reports_profit_and_loss_by_tracking_path
    assert_select ".empty-state", text: /No tracking categories yet/

    BankAccount.where(organization: @org).destroy_all
    Plutus::Account.where(tenant: @org).delete_all
    get reports_general_ledger_path(format: :pdf)
    assert_response :not_found
    get reports_general_ledger_path
    assert_select ".empty-state", text: /No accounts yet/
  end

  test "every report page has a title and takes a preset" do
    { reports_trial_balance_path => "Trial balance", reports_balance_sheet_path => "Balance sheet",
      reports_general_ledger_path => "Account transactions", reports_accounts_receivable_aging_path => "Receivables aging",
      reports_accounts_payable_aging_path => "Payables aging",
      reports_profit_and_loss_by_tracking_path => "Profit and loss by tracking" }.each do |path, title|
      get path, params: { preset: "last_month" }
      assert_response :success, path
      assert_select "title", text: /\A#{title}/
      assert_select "select[name=preset] option[selected][value=last_month]", 1, path
    end
  end

  test "a report's page has a title for the app's navigation bar" do
    get reports_profit_and_loss_path
    assert_select "title", text: /\AProfit and loss/
  end
end
