require "test_helper"

class Reports::BudgetReportsTest < ActiveSupport::TestCase
  TODAY = Date.new(2026, 4, 20)

  setup do
    @org = organizations(:one)
    Current.organization = @org
    @bank    = create_bank_account(@org, name: "Bank")
    @ar      = Plutus::Asset.create!(tenant: @org, name: "AR")
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "200")
    @grants  = Plutus::Revenue.create!(tenant: @org, name: "Grants", code: "210")
    @cogs    = Plutus::Expense.create!(tenant: @org, name: "Materials", code: "300", xero_type: "DIRECTCOSTS")
    @hosting = Plutus::Expense.create!(tenant: @org, name: "Hosting", code: "400")
    @travel  = Plutus::Expense.create!(tenant: @org, name: "Travel", code: "410")

    @budget = @org.budgets.create!(name: "Overall Budget")
    { @sales => [ 1000, 1000, 1000 ], @grants => [ 0, 500, 0 ], @cogs => [ 200, 200, 200 ], @hosting => [ 100, 100, 100 ] }.each do |account, amounts|
      amounts.each_with_index { |amount, i| @budget.lines.create!(account: account, month: Date.new(2026, 1 + i, 1), amount: amount) unless amount.zero? }
    end

    create_invoice(@org, client_name: "Acme", amount: 900,  receivable: @ar, revenue: @sales, date: Date.new(2026, 1, 10))
    create_invoice(@org, client_name: "Acme", amount: 1300, receivable: @ar, revenue: @sales, date: Date.new(2026, 3, 10))
    create_expense(@org, vendor: "Mill", amount: 150, category: @cogs, bank_account: @bank, date: Date.new(2026, 3, 11))
    create_expense(@org, vendor: "Hostco", amount: 130, category: @hosting, bank_account: @bank, date: Date.new(2026, 3, 12))
    create_expense(@org, vendor: "Rail", amount: 60, category: @travel, bank_account: @bank, date: Date.new(2026, 3, 13))
  end

  # ── Budget summary ──

  test "the budget summary is the budget laid out as a profit and loss, a column a month" do
    table = summary(from: "2026-01-01", to: "2026-03-31").to_table

    assert_equal "Budget summary", table.title
    assert_equal "Overall Budget · Jan 1 – Mar 31, 2026", table.subtitle
    assert_equal [ "Code", "Account", "Jan 2026", "Feb 2026", "Mar 2026", "Total" ], table.columns.map(&:label)
    assert_equal [ "Income", "Sales", "Grants", "Total income", "Cost of goods sold", "Materials", "Total cost of goods sold", "Gross profit",
                   "Expenses", "Hosting", "Total expenses", "Net income" ], labels(table)
    assert_equal [ 1000, 1000, 1000, 3000 ], amounts(table, "Sales")
    assert_equal [ 0, 500, 0, 500 ],         amounts(table, "Grants")
    assert_equal [ 700, 1200, 700, 2600 ],   amounts(table, "Net income")
    assert table.rows.none?(&:account), "a budget figure has no transactions behind it to link to"
  end

  test "the summary opens on this financial year by month, and takes the columns asked for" do
    assert_equal 13, summary({}).columns.size
    assert_equal [ "Jan 1 – Mar 31, 2026", "Apr 1 – Jun 30, 2026" ],
                 summary(from: "2026-01-01", to: "2026-06-30", split: "quarter", total: "0").columns.map(&:label)
  end

  # ── Budget variance ──

  test "the variance report sets actual beside budget for each row" do
    table = variance(from: "2026-03-01", to: "2026-03-31").to_table

    assert_equal "Budget variance", table.title
    assert_equal "Overall Budget · Mar 2026 · Accrual basis", table.subtitle
    assert_equal [ "Code", "Account", "Actual", "Budget", "Variance", "Variance %" ], table.columns.map(&:label)
    assert_equal %i[text text money money money percent], table.columns.map(&:type)
    assert_equal [ 1300, 1000, 300, 30 ],  amounts(table, "Sales")
    assert_equal [ 1300, 1000, 300, 30 ],  amounts(table, "Total income")
    assert_equal [ 1150, 800, 350, 43 ],   amounts(table, "Gross profit")
    assert_equal [ 960, 700, 260, 37 ],    amounts(table, "Net income")
  end

  test "spending over budget is a negative variance, under budget a positive one" do
    table = variance(from: "2026-03-01", to: "2026-03-31").to_table
    assert_equal [ 130, 100, -30, -30 ], amounts(table, "Hosting")
    assert_equal [ 150, 200, 50, 25 ],   amounts(table, "Materials")
    assert_equal [ 190, 100, -90, -90 ], amounts(table, "Total expenses")
  end

  test "with nothing budgeted the variance percent is blank; with nothing spent the row still shows" do
    table = variance(from: "2026-03-01", to: "2026-03-31").to_table
    travel = table.rows.find { |r| r.cells.include?("Travel") }
    assert_equal [ BigDecimal("60"), BigDecimal("0"), BigDecimal("-60"), nil ], travel.cells.drop(2)

    february = variance(from: "2026-02-01", to: "2026-02-28").to_table
    assert_equal [ 0, 500, -500, -100 ], amounts(february, "Grants")
  end

  test "year to date adds the same four columns for the financial year so far" do
    table = variance(from: "2026-03-01", to: "2026-03-31", ytd: "1").to_table
    assert_equal [ "Actual", "Budget", "Variance", "Variance %", "YTD Actual", "YTD Budget", "YTD Variance", "YTD Variance %" ], table.columns.drop(2).map(&:label)
    assert_equal [ 1300, 1000, 300, 30, 2200, 3000, -800, -26 ], amounts(table, "Sales")
  end

  test "only actual figures link to their transactions" do
    table = variance(from: "2026-03-01", to: "2026-03-31").to_table
    assert_equal @sales, table.rows.find { |r| r.cells.include?("Sales") }.account
    assert_equal [ true, false, false, false ], table.columns.drop(2).map { |c| c.source&.period.present? && !c.source.period.is_a?(Reports::BudgetPeriod) }
  end

  test "actuals follow the basis asked for" do
    table = variance(from: "2026-03-01", to: "2026-03-31", basis: "cash").to_table
    assert_equal "Overall Budget · Mar 2026 · Cash basis", table.subtitle
    assert_equal [ 0, 1000, -1000, -100 ], amounts(table, "Sales"), "nothing was paid in March"
  end

  test "a budget for one tracking option is compared with that option's actuals" do
    category = @org.tracking_categories.create!(name: "Class", options_attributes: [ { name: "North" } ])
    north    = category.options.first
    event    = @org.budgets.create!(name: "North", tracking_option: north)
    event.lines.create!(account: @sales, month: Date.new(2026, 3, 1), amount: 400)
    @org.documents.create!(date: Date.new(2026, 3, 20), documentable: Invoice.new(client_name: "Acme", due_date: Date.new(2026, 4, 20), receivable_account: @ar),
      line_items_attributes: [ { description: "x", quantity: 1, unit_amount: 450, account_id: @sales.id, tracking_option_ids: [ north.id ] } ])

    assert_equal [ 450, 400, 50, 12 ], amounts(variance(from: "2026-03-01", to: "2026-03-31", budget_id: event.id.to_s).to_table, "Sales")
  end

  test "which budget is asked for by id, another organisation's is never used, and the first is the default" do
    other = @org.budgets.create!(name: "Alternative")
    other.lines.create!(account: @sales, month: Date.new(2026, 3, 1), amount: 5)
    theirs = Organization.create!(name: "Elsewhere").budgets.create!(name: "Theirs")

    assert_equal other,   variance(from: "2026-03-01", to: "2026-03-31", budget_id: other.id.to_s).budget
    assert_equal other,   variance(from: "2026-03-01", to: "2026-03-31", budget_id: theirs.id.to_s).budget, "falls back to the first by name"
    assert_equal @budget, summary(budget_id: @budget.id.to_s).budget
  end

  # ── A budget column on the profit and loss ──

  test "the profit and loss shows a budget column beside each period when a budget is chosen" do
    table = pnl(from: "2026-01-01", to: "2026-03-31", split: "month", budget_id: @budget.id.to_s).to_table
    assert_equal [ "Code", "Account", "Jan 2026", "Budget", "Feb 2026", "Budget", "Mar 2026", "Budget" ], table.columns.map(&:label)
    assert_equal [ 900, 1000, 0, 1000, 1300, 1000 ], amounts(table, "Sales")
    assert_equal [ 900, 700, 0, 1200, 960, 700 ],    amounts(table, "Net income")
  end

  test "without a budget chosen the profit and loss is as it was" do
    assert Reports::ProfitAndLoss.offers?(:budget)
    assert_equal [ "Code", "Account", "Mar 2026" ], pnl(from: "2026-03-01", to: "2026-03-31").to_table.columns.map(&:label)
    assert_equal [ "Code", "Account", "Mar 2026" ], pnl(from: "2026-03-01", to: "2026-03-31", budget_id: "0").to_table.columns.map(&:label)
  end

  test "the budget chosen is part of the report's link" do
    options = Reports::Options.from_params({ preset: "last_month", budget_id: @budget.id.to_s }, today: TODAY)
    assert_equal({ "preset" => "last_month", "budget_id" => @budget.id.to_s }, options.to_query)
  end

  private

  def options(params, defaults = {}) = Reports::Options.from_params(params, today: TODAY, defaults: defaults)
  def summary(params)  = Reports::BudgetSummary.new(organization: @org, options: options(params, Reports::BudgetSummary::DEFAULTS))
  def variance(params) = Reports::BudgetVariance.new(organization: @org, options: options(params, Reports::BudgetVariance::DEFAULTS))
  def pnl(params)      = Reports::ProfitAndLoss.new(organization: @org, options: options(params))

  def labels(table) = table.rows.map { |r| r.cells[1] }
  def amounts(table, label) = table.rows.find { |r| r.cells.include?(label) }.cells.drop(2).map { |v| v.to_i }
end
