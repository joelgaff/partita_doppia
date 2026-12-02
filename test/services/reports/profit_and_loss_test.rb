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
    assert_equal "Mar 2026 · Accrual basis", table.subtitle
    assert_equal [ "Code", "Account", "Mar 2026" ], table.columns.map(&:label)
    assert_equal [ [ :section, "Income" ], [ :row, "Sales" ], [ :subtotal, "Total income" ],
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

  # ── Sections ──

  def with_every_section
    @freight  = Plutus::Expense.create!(tenant: @org, name: "Freight", code: "310", xero_type: "DIRECT COSTS")
    @interest = Plutus::Revenue.create!(tenant: @org, name: "Interest", code: "270", xero_type: "OTHER INCOME")
    @fines    = Plutus::Expense.create!(tenant: @org, name: "Fines", code: "490", xero_type: "OTHER EXPENSE")
    create_expense(@org, vendor: "Carrier", amount: 200, category: @freight, bank_account: @bank, date: Date.new(2026, 3, 14))
    create_expense(@org, vendor: "City", amount: 30, category: @fines, bank_account: @bank, date: Date.new(2026, 3, 15))
    sale(Date.new(2026, 3, 31), 20, account: @interest)
  end

  test "with every kind of account the statement runs income, cost of goods sold, gross profit, operating expenses, operating profit, other income and expenses, net profit" do
    with_every_section
    table = report(preset: "last_month").to_table
    assert_equal [ [ :section, "Income" ], [ :row, "Sales" ], [ :subtotal, "Total income" ],
                   [ :section, "Cost of goods sold" ], [ :row, "Freight" ], [ :subtotal, "Total cost of goods sold" ],
                   [ :total, "Gross profit" ],
                   [ :section, "Expenses" ], [ :row, "Hosting" ], [ :subtotal, "Total expenses" ],
                   [ :total, "Operating profit" ],
                   [ :section, "Other income" ], [ :row, "Interest" ], [ :subtotal, "Total other income" ],
                   [ :section, "Other expenses" ], [ :row, "Fines" ], [ :subtotal, "Total other expenses" ],
                   [ :total, "Net income" ] ], table.rows.map { |r| [ r.kind, r.cells[1] ] }
    assert_equal [ 1500 ], amounts(table, "Total income")
    assert_equal [ 1300 ], amounts(table, "Gross profit")
    assert_equal [ 1000 ], amounts(table, "Operating profit")
    assert_equal [ 990 ],  amounts(table, "Net income")
  end

  test "the profit lines are there to be read, and net profit is what net income always was" do
    with_every_section
    r = report(preset: "last_month")
    assert_equal [ 1300, 1000, 990 ], [ r.gross_profit, r.operating_profit, r.net_profit ].map(&:to_i)
    assert_equal r.net_income, r.net_profit
    assert_equal BigDecimal("1520"), r.total_revenue    # every revenue account, other income included
    assert_equal BigDecimal("530"),  r.total_expenses
    assert_equal %i[income cost_of_sales operating_expense other_income other_expense], r.sections.map(&:key)
    assert_equal [ "Freight" ], r.sections.second.accounts.map(&:name)
  end

  test "a books with only sales and overheads skips the lines that would say nothing" do
    assert_not_includes labels(report(preset: "last_month").to_table), "Gross profit"
    assert_not_includes labels(report(preset: "last_month").to_table), "Operating profit"
  end

  test "an empty section shows when zero rows are asked for and it has accounts" do
    Plutus::Expense.create!(tenant: @org, name: "Freight", code: "310", xero_type: "DIRECT COSTS")
    assert_not_includes labels(report(preset: "last_month").to_table), "Cost of goods sold"
    table = report(preset: "last_month", zero_rows: "1").to_table
    assert_includes labels(table), "Cost of goods sold"
    assert_equal [ 1500 ], amounts(table, "Gross profit")
  end

  test "month by month, each column's net profit is that month's own report" do
    with_every_section
    table = report(from: "2026-01-01", to: "2026-12-31", split: "month").to_table
    assert_equal 12, table.columns.count { |c| c.type == :money }
    (1..12).each do |month|
      first = Date.new(2026, month, 1)
      alone = Reports::ProfitAndLoss.new(organization: @org, from: first, to: first.end_of_month)
      assert_equal alone.net_profit.to_i, amounts(table, "Net income")[month - 1], first.strftime("%b")
    end
  end

  test "percent of income divides by total income, other income left out" do
    with_every_section
    table = report(preset: "last_month", percent_of_income: "1").to_table
    assert_equal [ 200, 13.3 ], table.rows.find { |r| r.cells.include?("Freight") }.cells.drop(2).map(&:to_f)
    assert_equal BigDecimal("66"), table.rows.find { |r| r.cells.include?("Net income") }.cells.last
  end

  test "the subtitle is the whole range asked for, however it is cut into columns" do
    assert_equal "Jan 1 – Mar 31, 2026", report(from: "2026-01-01", to: "2026-03-31", split: "month").subtitle
    assert_equal "Mar 2026", report(preset: "last_month", compare_count: "3").subtitle
  end

  test "percent of income is each figure over that period's revenue" do
    table = report(preset: "last_month", percent_of_income: "1").to_table
    assert_equal %i[text text money percent], table.columns.map(&:type)
    assert_equal [ 300, 20 ], amounts(table, "Hosting")
    assert_equal [ 1500, 100 ], amounts(table, "Total income")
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
    assert_equal [ "Expenses", "Hosting", "Total expenses", "Net income" ], labels(table) - [ "Income", "Total income" ]
    assert_equal [ -300 ], amounts(table, "Net income")
  end

  test "however many columns, the ledger is read once for each" do
    r = report(from: "2026-01-01", to: "2026-03-31", split: "month", total: "1")
    assert_queries_count(4) { r.to_table }   # the accounts, then a query a month
  end

  # ── Cash basis ──

  test "on cash basis an invoice is income when it is paid, in the column the payment falls in" do
    january = @org.documents.invoices.find_by!(date: Date.new(2026, 1, 15))
    january.payments.create!(organization: @org, amount: 40, paid_on: Date.new(2026, 2, 20), bank_account: @bank)
    january.payments.create!(organization: @org, amount: 60, paid_on: Date.new(2026, 3, 20), bank_account: @bank)

    table = report(from: "2026-01-01", to: "2026-03-31", split: "month", total: "1", basis: "cash").to_table
    assert_equal [ 0, 40, 60, 100 ],     amounts(table, "Sales")
    assert_equal [ 0, 50, 300, 350 ],    amounts(table, "Hosting"), "an expense is cash already"
    assert_equal [ 0, -10, -240, -250 ], amounts(table, "Net income")
    assert_equal [ 100, 400, 1500, 2000 ], amounts(report(from: "2026-01-01", to: "2026-03-31", split: "month", total: "1").to_table, "Sales")
  end

  test "cash basis keeps to a tracking filter" do
    @org.documents.invoices.find_by!(date: Date.new(2026, 3, 5)).payments.create!(organization: @org, amount: 250, paid_on: Date.new(2026, 3, 30), bank_account: @bank)
    @org.documents.invoices.find_by!(date: Date.new(2026, 3, 20)).payments.create!(organization: @org, amount: 500, paid_on: Date.new(2026, 3, 30), bank_account: @bank)

    assert_equal BigDecimal("750"), report(preset: "last_month", basis: "cash").total_revenue
    assert_equal BigDecimal("250"), report(preset: "last_month", basis: "cash", tracking_option_ids: [ @north.id.to_s ]).total_revenue
  end

  test "the report says which basis it is on, under the dates" do
    assert Reports::ProfitAndLoss.offers?(:basis)
    assert_equal "Mar 2026 · Cash basis",    report(preset: "last_month", basis: "cash").to_table.subtitle
    assert_equal "Mar 2026 · Accrual basis", report(preset: "last_month").to_table.subtitle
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
