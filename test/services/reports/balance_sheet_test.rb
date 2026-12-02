require "test_helper"

class Reports::BalanceSheetTest < ActiveSupport::TestCase
  setup do
    @org = organizations(:one)
    Current.organization = @org
    @bank  = Plutus::Asset.create!(tenant: @org, name: "Bank")
    @sales = Plutus::Revenue.create!(tenant: @org, name: "Sales")
    @rent  = Plutus::Expense.create!(tenant: @org, name: "Rent")
    @owner = Plutus::Equity.create!(tenant: @org, name: "Owner capital")

    post Date.new(2024, 3, 1),  debit: @bank, credit: @owner, amount: 1000   # capital, no earnings
    post Date.new(2024, 6, 1),  debit: @bank, credit: @sales, amount: 500
    post Date.new(2024, 7, 1),  debit: @rent, credit: @bank,  amount: 200    # 2024: +300
    post Date.new(2025, 2, 1),  debit: @rent, credit: @bank,  amount: 50     # 2025: -50
    post Date.new(2026, 1, 15), debit: @bank, credit: @sales, amount: 120    # 2026 so far: +120
    post Date.new(2026, 9, 1),  debit: @bank, credit: @sales, amount: 999    # after the as-of date
  end

  test "splits earnings into prior years and the year in progress" do
    r = Reports::BalanceSheet.new(organization: @org, as_of: Date.new(2026, 6, 30))

    assert_equal [ [ 2024, 300 ], [ 2025, -50 ] ], r.prior_year_rows.map { |y| [ y.year, y.amount.to_i ] }
    assert_equal BigDecimal("250"), r.retained_earnings
    assert_equal BigDecimal("120"), r.current_year_earnings
    assert_equal BigDecimal("370"), r.net_income
    assert_equal Date.new(2026, 1, 1), r.current_year_start
    assert r.balanced?
    assert_equal BigDecimal("1370"), r.total_assets
  end

  test "a year with nothing earned is not listed" do
    post Date.new(2023, 5, 1), debit: @bank, credit: @owner, amount: 10
    r = Reports::BalanceSheet.new(organization: @org, as_of: Date.new(2026, 6, 30))
    assert_equal [ 2024, 2025 ], r.prior_year_rows.map(&:year)
  end

  test "an as-of date inside the first year has no retained earnings" do
    r = Reports::BalanceSheet.new(organization: @org, as_of: Date.new(2024, 6, 30))
    assert_empty r.prior_year_rows
    assert_equal BigDecimal("500"), r.current_year_earnings
    assert r.balanced?
  end

  test "with options it is a column per date, each balancing on its own" do
    r = sheet(as_of: "2026-06-30", compare_count: "2", compare_unit: "year")
    assert_equal [ "Jun 30, 2026", "Jun 30, 2025", "Jun 30, 2024" ], r.columns.map(&:label)
    table = r.to_table

    assert_equal [ 1370, 1250, 1500 ], amounts(table, "Total assets")
    assert_equal [ 250, 300, 0 ],      amounts(table, "Retained earnings")
    assert_equal [ 120, -50, 500 ],    amounts(table, "Current year earnings")
    assert_equal [ 1370, 1250, 1500 ], amounts(table, "Total liabilities and equity")
    assert r.balanced?
  end

  test "the table runs assets, liabilities, equity, with the earnings the ledger hasn't closed" do
    table = sheet(as_of: "2026-06-30").to_table
    assert_equal "Balance sheet", table.title
    assert_equal "As of Jun 30, 2026 · Accrual basis", table.subtitle
    assert_equal [ [ :section, "Assets" ], [ :row, "Bank" ], [ :subtotal, "Total assets" ],
                   [ :section, "Liabilities" ], [ :subtotal, "Total liabilities" ],
                   [ :section, "Equity" ], [ :row, "Owner capital" ], [ :row, "Retained earnings" ],
                   [ :note, "2024" ], [ :note, "2025" ], [ :row, "Current year earnings" ], [ :subtotal, "Total equity" ],
                   [ :total, "Total liabilities and equity" ] ], table.rows.map { |r| [ r.kind, r.cells[1] ] }
    assert_equal [ 300 ], amounts(table, "2024")
    assert_equal [ 1370 ], amounts(table, "Total equity")
  end

  test "the year-by-year breakdown is left out when comparing dates" do
    table = sheet(as_of: "2026-06-30", compare_count: "1").to_table
    assert_empty table.rows.select { |r| r.kind == :note }
  end

  test "earnings follow the financial year: one ending in June closes June's earnings into retained" do
    r = sheet({ as_of: "2026-08-31" }, fiscal_year_end_month: 6)
    # Years ending June 2024 (+500), June 2025 (-200 -50) and June 2026 (+120); nothing yet in the one in progress.
    assert_equal [ [ 2024, 500 ], [ 2025, -250 ], [ 2026, 120 ] ], r.prior_year_rows.map { |y| [ y.year, y.amount.to_i ] }
    assert_equal BigDecimal("370"), r.retained_earnings
    assert_equal BigDecimal("0"),   r.current_year_earnings
    assert_equal Date.new(2026, 7, 1), r.current_year_start
    assert r.balanced?
  end

  test "a few queries a date, however many accounts" do
    r = sheet(as_of: "2026-06-30", compare_count: "1")
    # The accounts; to-date and year-so-far for each date; and before-this-year once, the two dates being in one year.
    assert_queries_count(6) { r.to_table }
  end

  private

  def sheet(given = nil, fiscal_year_end_month: 12, **params)
    params  = given || params
    options = Reports::Options.from_params(params, today: Date.new(2026, 9, 15), fiscal_year_end_month: fiscal_year_end_month, defaults: { preset: nil })
    Reports::BalanceSheet.new(organization: @org, options: options)
  end

  def amounts(table, label) = table.rows.find { |r| r.cells.include?(label) }.cells.drop(2).map(&:to_i)

  def post(date, debit:, credit:, amount:)
    Ledger.post(description: "t", commercial_document: nil, date: date,
                debits: [ { account: debit, amount: amount } ],
                credits: [ { account: credit, amount: amount } ])
  end
end
