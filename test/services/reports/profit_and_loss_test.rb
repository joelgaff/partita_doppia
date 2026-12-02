require "test_helper"

class Reports::ProfitAndLossTest < ActiveSupport::TestCase
  TODAY = Date.new(2026, 4, 20)

  setup do
    @org = organizations(:one)
    Current.organization = @org
    @klass = @org.tracking_categories.create!(name: "Class", options_attributes: [ { name: "North" }, { name: "South" } ])
    @north = @klass.options.find_by!(name: "North")
    @bank    = create_bank_account(@org, name: "Bank")
    @ar      = Plutus::Asset.create!(tenant: @org, name: "AR")
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "200")
    @grants  = Plutus::Revenue.create!(tenant: @org, name: "Grants", code: "210")
    @hosting = Plutus::Expense.create!(tenant: @org, name: "Hosting", code: "400")
    @idle    = Plutus::Expense.create!(tenant: @org, name: "Never used", code: "499")

    sale Date.new(2026, 1, 15), 100
    sale Date.new(2026, 2, 10), 400
    sale Date.new(2026, 3, 5),  1000, tracking: [ @north ]
    sale Date.new(2026, 3, 20), 500
    create_expense(@org, vendor: "Hostco", amount: 50,  category: @hosting, bank_account: @bank, date: Date.new(2026, 2, 12))
    create_expense(@org, vendor: "Hostco", amount: 300, category: @hosting, bank_account: @bank, date: Date.new(2026, 3, 12))
  end

  test "without options it is one column over the dates given, as before" do
    r = Reports::ProfitAndLoss.new(organization: @org, from: Date.new(2026, 3, 1), to: Date.new(2026, 3, 31))
    assert_equal BigDecimal("1500"), r.total_revenue
    assert_equal BigDecimal("300"),  r.total_expenses
    assert_equal BigDecimal("1200"), r.net_income
    assert_equal 1, r.columns.size
  end

  test "with options, the plain figures are the first column's" do
    r = report(preset: "last_month", compare_count: "2")
    assert_equal BigDecimal("1200"), r.net_income
    assert_equal [ "Mar 2026", "Feb 2026", "Jan 2026" ], r.columns.map(&:label)
  end

  test "the table has a section each for revenue and expenses, their totals and net income" do
    table = report(preset: "last_month").to_table
    assert_equal "Profit and loss", table.title
    assert_equal "Mar 2026", table.subtitle
    assert_equal [ "Code", "Account", "Mar 2026" ], table.columns.map(&:label)
    assert_equal [ [ :section, "Revenue" ], [ :row, "Sales" ], [ :subtotal, "Total revenue" ],
                   [ :section, "Expenses" ], [ :row, "Hosting" ], [ :subtotal, "Total expenses" ],
                   [ :total, "Net income" ] ], table.rows.map { |r| [ r.kind, r.cells[1] ] }
    assert_equal [ "200", "Sales", BigDecimal("1500") ], table.rows[1].cells
    assert_equal @sales, table.rows[1].account
    assert_equal BigDecimal("1200"), table.rows.last.cells.last
  end

  test "comparison columns each carry their own period's figures" do
    table = report(preset: "last_month", compare_count: "2").to_table
    assert_equal [ 1500, 400, 100 ], amounts(table, "Sales")
    assert_equal [ 300, 50, 0 ],     amounts(table, "Hosting")
    assert_equal [ 1200, 350, 100 ], amounts(table, "Net income")
  end

  test "variance is this period less the one before" do
    table = report(preset: "last_month", compare_count: "1").to_table
    assert_equal [ "Code", "Account", "Mar 2026", "Feb 2026", "Variance" ], table.columns.map(&:label)
    assert_equal [ 1500, 400, 1100 ], amounts(table, "Sales")
    assert_equal [ 1200, 350, 850 ],  amounts(table, "Net income")
  end

  test "a column a month with a total, and year to date" do
    table = report(from: "2026-01-01", to: "2026-03-31", split: "month", total: "1").to_table
    assert_equal [ 100, 400, 1500, 2000 ], amounts(table, "Sales")
    assert_equal [ 100, 350, 1200, 1650 ], amounts(table, "Net income")

    assert_equal [ 1500, 2000 ], amounts(report(preset: "last_month", ytd: "1").to_table, "Sales")
  end

  test "the subtitle is the whole range asked for, however it is cut into columns" do
    assert_equal "Jan 1 – Mar 31, 2026", report(from: "2026-01-01", to: "2026-03-31", split: "month").to_table.subtitle
    assert_equal "Mar 2026", report(preset: "last_month", compare_count: "3").to_table.subtitle
  end

  test "percent of income is each figure over that period's revenue" do
    table = report(preset: "last_month", percent_of_income: "1").to_table
    assert_equal %i[text text money percent], table.columns.map(&:type)
    assert_equal [ 300, 20 ], amounts(table, "Hosting")
    assert_equal [ 1500, 100 ], amounts(table, "Total revenue")
    assert_equal [ 1200, 80 ], amounts(table, "Net income")
  end

  test "percent of income is blank when the period earned nothing" do
    table = report(from: "2025-06-01", to: "2025-06-30", percent_of_income: "1", zero_rows: "1").to_table
    assert_nil table.rows.find { |r| r.cells[1] == "Hosting" }.cells.last
  end

  test "accounts with nothing in any column are left out unless asked for" do
    assert_not_includes labels(report(preset: "last_month").to_table), "Never used"
    assert_not_includes labels(report(preset: "last_month").to_table), "Grants"
    assert_includes labels(report(preset: "last_month", zero_rows: "1").to_table), "Never used"
    # Nothing in March, something in February: the row stays because one column has a figure.
    @grant = sale(Date.new(2026, 2, 1), 70, account: @grants)
    assert_equal [ 0, 70 ], amounts(report(preset: "last_month", compare_count: "1").to_table, "Grants").first(2)
  end

  test "codes can be hidden" do
    table = report(preset: "last_month", show_codes: "0").to_table
    assert_equal [ "Account", "Mar 2026" ], table.columns.map(&:label)
    assert_equal [ "Sales", BigDecimal("1500") ], table.rows[1].cells
  end

  test "a tracking filter reads the lines that carry the option" do
    table = report(preset: "last_month", tracking_option_ids: [ @north.id.to_s ]).to_table
    assert_equal [ 1000 ], amounts(table, "Sales")
    assert_equal [ 1000 ], amounts(table, "Net income")
    assert_not_includes labels(table), "Hosting"
  end

  test "an account filter keeps only those accounts" do
    table = report(preset: "last_month", account_ids: [ @hosting.id.to_s ]).to_table
    assert_equal [ "Expenses", "Hosting", "Total expenses", "Net income" ], labels(table) - [ "Revenue", "Total revenue" ]
    assert_equal [ -300 ], amounts(table, "Net income")
  end

  test "however many columns, the ledger is read once for each" do
    r = report(from: "2026-01-01", to: "2026-03-31", split: "month", total: "1")
    assert_queries_count(4) { r.to_table }   # the accounts, then a query a month
  end

  private

  def report(params)
    options = Reports::Options.from_params(params, today: TODAY)
    Reports::ProfitAndLoss.new(organization: @org, options: options)
  end

  def labels(table) = table.rows.map { |r| r.cells[table.columns.index { |c| c.label == "Account" }] }

  def amounts(table, label)
    first = table.columns.index { |c| c.type != :text }
    table.rows.find { |r| r.cells.include?(label) }.cells.drop(first).map { |v| v.to_i }
  end

  def sale(date, amount, tracking: [], account: @sales)
    @org.documents.create!(date: date, documentable: Invoice.new(client_name: "Acme", due_date: date + 30, receivable_account: @ar),
      line_items_attributes: [ { description: "x", quantity: 1, unit_amount: amount, account_id: account.id, tracking_option_ids: tracking.map(&:id) } ])
  end
end
