require "test_helper"

class Reports::TrackingReportsTest < ActiveSupport::TestCase
  TODAY = Date.new(2026, 4, 20)

  setup do
    @org = organizations(:one)
    Current.organization = @org
    @klass = @org.tracking_categories.create!(name: "Class", options_attributes: [ { name: "South", position: 2 }, { name: "North", position: 1 }, { name: "Retired", position: 3, active: false } ])
    @year  = @org.tracking_categories.create!(name: "Event Year", options_attributes: [ { name: "2025" }, { name: "2026" } ])
    @north, @south = @klass.options.find_by!(name: "North"), @klass.options.find_by!(name: "South")
    @y2025, @y2026 = @year.options.find_by!(name: "2025"), @year.options.find_by!(name: "2026")
    @bank    = create_bank_account(@org, name: "Bank")
    @ar      = Plutus::Asset.create!(tenant: @org, name: "AR")
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "200")
    @cogs    = Plutus::Expense.create!(tenant: @org, name: "Materials", code: "300", xero_type: "DIRECTCOSTS")
    @hosting = Plutus::Expense.create!(tenant: @org, name: "Hosting", code: "400")

    @big = invoice([ [ 1000, [ @north, @y2026 ] ], [ 400, [ @north, @y2025 ] ], [ 500, [ @south, @y2026 ] ], [ 25, [] ] ])
    spend @cogs, 300, [ @north, @y2026 ]
    spend @hosting, 80, [ @south, @y2026 ]
    spend @hosting, 20, []
  end

  # ── P&L by tracking ──

  test "it is the profit and loss with a column an option, in the option's order, then unassigned and a total" do
    table = by_tracking.to_table
    assert_equal "Profit and loss by Class", table.title
    assert_equal [ "Code", "Account", "North", "South", "Unassigned", "Total" ], table.columns.map(&:label), "by position; an archived option with nothing is left out"
    assert_equal [ "Income", "Sales", "Total income", "Cost of goods sold", "Materials", "Total cost of goods sold", "Gross profit",
                   "Expenses", "Hosting", "Total expenses", "Net income" ], table.rows.map { |r| r.cells[1] }
    assert_equal [ 1400, 500, 25, 1925 ], amounts(table, "Sales")
    assert_equal [ 1100, 500, 25, 1625 ], amounts(table, "Gross profit")
    assert_equal [ 1100, 420, 5, 1525 ],  amounts(table, "Net income")
    assert_equal Reports::ProfitAndLoss.new(organization: @org, options: options(march)).net_income, by_tracking.ledger_net_income
  end

  test "an archived option shows once it has figures in the dates" do
    retired = @klass.options.find_by!(name: "Retired")
    spend @hosting, 7, [ retired ]
    assert_equal [ "North", "South", "Retired", "Unassigned", "Total" ], by_tracking.to_table.columns.drop(2).map(&:label)
  end

  test "split by one category and filtered by an option of the other, each cell is the P&L filtered by both" do
    table = by_tracking(tracking_option_ids: [ @y2026.id.to_s ]).to_table
    assert_equal [ 1000, 500, 0, 1500 ], amounts(table, "Sales")
    both = Reports::ProfitAndLoss.new(organization: @org, options: options(march.merge(tracking_option_ids: [ @north.id.to_s, @y2026.id.to_s ])))
    assert_equal both.net_income.to_i, amounts(table, "Net income").first
    assert_equal 700, amounts(table, "Net income").first
  end

  test "on cash basis a half-paid invoice puts half of each line in its option's column" do
    @big.payments.create!(organization: @org, amount: 962.5, paid_on: Date.new(2026, 3, 20), bank_account: @bank)
    table = by_tracking(basis: "cash").to_table
    assert_equal [ 700, 250, 12, 962 ], amounts(table, "Sales")
    assert_equal "Mar 2026 · Cash basis", table.subtitle
  end

  test "the older questions it answered still work" do
    r = by_tracking
    none = Reports::ProfitAndLossByTracking::UNASSIGNED
    assert_equal BigDecimal("1400"), r.column_total(r.revenue_rows, @north)
    assert_equal BigDecimal("100"),  r.column_total(r.expense_rows, none) + r.column_total(r.expense_rows, @south)
    assert_equal BigDecimal("1100"), r.net_income(@north)
    assert_equal r.ledger_net_income, r.total_revenue - r.total_expenses
  end

  # ── Tracking summary ──

  test "the tracking summary is income, expenses and net for each option, unassigned included, adding up to the P&L" do
    report = Reports::TrackingSummary.new(organization: @org, category: @klass, options: options(march))
    table  = report.to_table

    assert_equal "Tracking summary: Class", table.title
    assert_equal [ "Class", "Income", "Expenses", "Net" ], table.columns.map(&:label)
    assert_equal [ [ "North", 1400, 300, 1100 ], [ "South", 500, 80, 420 ], [ "Unassigned", 25, 20, 5 ], [ "Total", 1925, 400, 1525 ] ],
                 table.rows.map { |r| [ r.cells.first, *r.cells.drop(1).map(&:to_i) ] }
    assert_equal amounts(by_tracking.to_table, "Net income"), table.rows.map { |r| r.cells.last.to_i }
    pnl = Reports::ProfitAndLoss.new(organization: @org, options: options(march))
    assert_equal [ pnl.total_revenue, pnl.total_expenses, pnl.net_income ], table.rows.last.cells.drop(1)
  end

  private

  def march = { from: "2026-03-01", to: "2026-03-31" }
  def options(params) = Reports::Options.from_params(params, today: TODAY)
  def by_tracking(**params) = Reports::ProfitAndLossByTracking.new(organization: @org, category: @klass, options: options(march.merge(params)))
  def amounts(table, label) = table.rows.find { |r| r.cells[1] == label }.cells.drop(2).map(&:to_i)

  def invoice(lines)
    @org.documents.create!(date: Date.new(2026, 3, 5), documentable: Invoice.new(client_name: "Acme", due_date: Date.new(2026, 4, 4), receivable_account: @ar),
      line_items_attributes: lines.map { |amount, opts| { description: "x", quantity: 1, unit_amount: amount, account_id: @sales.id, tracking_option_ids: opts.map(&:id) } })
  end

  def spend(account, amount, opts)
    @org.documents.create!(date: Date.new(2026, 3, 10), contact_name: "Vendor", documentable: Expense.new(vendor: "Vendor", bank_account: @bank),
      line_items_attributes: [ { description: "x", quantity: 1, unit_amount: amount, account_id: account.id, tracking_option_ids: opts.map(&:id) } ])
  end
end
