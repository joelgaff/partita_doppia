require "test_helper"

class Budgets::GridTest < ActiveSupport::TestCase
  setup do
    @org = organizations(:one)
    Current.organization = @org
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "200")
    @grants  = Plutus::Revenue.create!(tenant: @org, name: "Grants", code: "210")
    @cogs    = Plutus::Expense.create!(tenant: @org, name: "Materials", code: "300", xero_type: "DIRECTCOSTS")
    @hosting = Plutus::Expense.create!(tenant: @org, name: "Hosting", code: "400")
    @retired = Plutus::Expense.create!(tenant: @org, name: "Fax", code: "410", archived_at: Time.current)
    @gone    = Plutus::Expense.create!(tenant: @org, name: "Telex", code: "420", archived_at: Time.current)
    @bank    = Plutus::Asset.create!(tenant: @org, name: "Bank", code: "100")
    @budget  = @org.budgets.create!(name: "Overall Budget")
    { [ @sales, 1 ] => 1000, [ @sales, 2 ] => 1200, [ @cogs, 1 ] => 300, [ @hosting, 1 ] => 100, [ @hosting, 3 ] => 150, [ @retired, 2 ] => 5 }.each do |(account, month), amount|
      @budget.lines.create!(account: account, month: Date.new(2026, month, 1), amount: amount)
    end
    @grid = Budgets::Grid.new(@budget, start: Date.new(2026, 1, 15), months: 3)
  end

  test "the columns are whole months from the start" do
    assert_equal [ Date.new(2026, 1, 1), Date.new(2026, 2, 1), Date.new(2026, 3, 1) ], @grid.months
  end

  test "rows are the profit and loss accounts by section, archived ones only when they hold a figure" do
    assert_equal({ "Income" => %w[Sales Grants], "Cost of goods sold" => %w[Materials], "Expenses" => %w[Hosting Fax] },
                 @grid.sections.to_h { |s| [ s.name, s.accounts.map(&:name) ] })
  end

  test "it answers each cell, and totals by row, by section and month, and for the lot" do
    assert_equal BigDecimal("1200"), @grid.amount(@sales, Date.new(2026, 2, 1))
    assert_nil @grid.amount(@grants, Date.new(2026, 2, 1))
    assert_equal BigDecimal("2200"), @grid.row_total(@sales)
    expenses = @grid.sections.find { |s| s.key == :operating_expense }
    assert_equal [ 100, 5, 150 ], @grid.months.map { |m| @grid.section_total(expenses, m).to_i }
    assert_equal [ 600, 1195, -150 ], @grid.months.map { |m| @grid.net(m).to_i }, "income less every kind of expense"
    assert_equal BigDecimal("1645"), @grid.net_total
  end

  test "it opens on the financial year holding today when no start is given, or the budget's first month" do
    assert_equal Date.new(2026, 1, 1), Budgets::Grid.new(@budget).months.first
    assert_equal 12, Budgets::Grid.new(@budget).months.size
    empty = @org.budgets.create!(name: "Next")
    @org.settings.update!(financial_year_end_month: 6)
    assert_equal Date.new(2026, 7, 1), Budgets::Grid.new(empty, today: Date.new(2026, 9, 9)).months.first
  end
end
