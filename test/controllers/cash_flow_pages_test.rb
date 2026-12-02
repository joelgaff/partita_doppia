require "test_helper"
require "csv"

class CashFlowPagesTest < ActionDispatch::IntegrationTest
  include ActionView::RecordIdentifier

  setup do
    @org = organizations(:one)
    sign_in_as_launchpad_user(@org)
    Current.organization = @org
    @bank    = create_bank_account(@org, name: "Checking", code: "100")
    @savings = create_bank_account(@org, name: "Savings", code: "101", kind: "savings")
    @ar      = Plutus::Asset.create!(tenant: @org, name: "AR", code: "120")
    @ap      = Plutus::Liability.create!(tenant: @org, name: "AP", code: "300")
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "200")
    @hosting = Plutus::Expense.create!(tenant: @org, name: "Hosting", code: "400")
    @org.settings.update!(receivable_account: @ar, payable_account: @ap)
    paid = create_invoice(@org, client_name: "Acme", amount: 1000, receivable: @ar, revenue: @sales, date: Date.new(2026, 3, 1))
    paid.payments.create!(organization: @org, amount: 1000, paid_on: Date.new(2026, 3, 10), bank_account: @bank)
    create_expense(@org, vendor: "Hostco", amount: 300, category: @hosting, bank_account: @bank, date: Date.new(2026, 3, 12))
    @owed = create_invoice(@org, client_name: "Birch", amount: 400, receivable: @ar, revenue: @sales, date: Date.current - 5, due_date: Date.current + 3)
    @bill = create_bill(@org, vendor: "Hostco", amount: 250, category: @hosting, payable: @ap, date: Date.current - 20)
    Current.reset
  end

  def frame = "turbo-frame##{dom_id(@org, :report)}"
  def march = { from: "2026-03-01", to: "2026-03-31" }

  test "Reports links to the cash summary, the cash flow statement and the projection" do
    get reports_path
    [ reports_cash_summary_path, reports_cash_flow_statement_path, reports_cash_projection_path ].each { |path| assert_select "main a[href=?]", path }
  end

  test "the cash summary page shows income, expenses and the cash balance, and offers the average" do
    get reports_cash_summary_path(march)
    assert_select "#{frame} .report-head", text: /Cash summary/
    assert_select "#{frame} tr.section td", text: "Less expenses"
    assert_select "#{frame} tr.grand-total td.num", text: "$700.00", minimum: 2
    assert_select "form.report-toolbar input[type=checkbox][name=average]"
    assert_select "#{frame} .notice", false

    get reports_cash_summary_path(march.merge(average: "1", format: :csv))
    assert_equal [ "Code", "Account", "Mar 2026", "Monthly average (YTD)", "Variance %" ], CSV.parse(response.body).first
  end

  test "the cash flow statement has a page and exports" do
    get reports_cash_flow_statement_path(march)
    assert_select "#{frame} td", text: "Receipts from customers"
    assert_select "#{frame} td.num", text: "$1,000.00"
    get reports_cash_flow_statement_path(march.merge(format: :pdf))
    assert_equal "application/pdf", response.media_type
    assert SavedReport::TYPES.key?("cash_summary") && SavedReport::TYPES.key?("cash_flow_statement")
  end

  test "the projection shows three figures, a chart drawn in the page, and what falls due each week" do
    get reports_cash_projection_path
    assert_response :success
    assert_select "title", text: /\ACash projection/
    assert_select ".kpi-card", text: /Owed to you\s*\$400\.00/
    assert_select ".kpi-card", text: /To pay\s*\$250\.00/
    assert_select ".kpi-card", text: /Balance in 30 days\s*\$850\.00/
    assert_select "svg.projection-chart[role=img][aria-label*='$700.00']" do
      assert_select "polyline"
    end
    assert_select "script[src*='chart']", false
    assert_select "table a[href=?]", invoice_path(@owed)
    assert_select "table a[href=?]", bill_path(@bill)
    assert_select "form select[name=days] option[selected][value='30']"
    assert_select "form input[type=checkbox][name='bank_account_ids[]'][value=?][checked]", @bank.id.to_s

    get reports_cash_projection_path(days: 7, bank_account_ids: [ @savings.id ])
    assert_select ".kpi-card", text: /Balance in 7 days\s*\$400\.00/
    assert_select "table a[href=?]", bill_path(@bill), count: 0
    assert_select "form input[type=checkbox][name='bank_account_ids[]'][value=?]:not([checked])", @bank.id.to_s
  end
end
