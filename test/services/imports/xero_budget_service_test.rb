require "test_helper"
require "csv"

class Imports::XeroBudgetServiceTest < ActiveSupport::TestCase
  setup do
    @org = organizations(:one)
    Current.organization = @org
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "200")
    @grants  = Plutus::Revenue.create!(tenant: @org, name: "Grants", code: "210")
    @cogs    = Plutus::Expense.create!(tenant: @org, name: "Cost of materials", code: "300", xero_type: "DIRECTCOSTS")
    @hosting = Plutus::Expense.create!(tenant: @org, name: "Hosting", code: "400")
    @office  = Plutus::Expense.create!(tenant: @org, name: "Office Supplies", code: "420")
    @budget  = @org.budgets.create!(name: "Overall Budget")
  end

  def import(source = file_fixture("xero/budget.csv").read) = Imports::XeroBudgetService.new(source, budget: @budget).call
  def figure(account, month) = @budget.lines.find_by(account: account, month: Date.new(2026, month, 1))&.amount

  test "Xero's Budget Manager export comes in as it is: a figure for each account and month" do
    result = import

    assert_equal 15, result.created, result.errors.inspect
    assert_equal BigDecimal("1000"), figure(@sales, 1)
    assert_equal BigDecimal("2500"), figure(@sales, 6)
    assert_equal BigDecimal("500"),  figure(@grants, 3)
    assert_equal BigDecimal("150"),  figure(@hosting, 6)
    assert_nil figure(@sales, 4), "a zero in the file is an empty cell here"
  end

  test "an account is found by the code in brackets, whatever it is called here, or else by its name" do
    import
    assert_equal BigDecimal("300"), figure(@cogs, 1), "Materials (300) is our Cost of materials"
    assert_equal BigDecimal("25"),  figure(@office, 1), "no code in the file, so by name"
  end

  test "an account the chart doesn't have is reported, not created; headings and totals are passed over quietly" do
    result = assert_no_difference -> { Plutus::Account.count } do
      import
    end
    assert_equal [ "Carrier Pigeons (499): not in the chart of accounts" ], result.errors
    assert_equal 1, result.skipped
  end

  test "importing again replaces the figures for the months in the file and leaves other months alone" do
    import
    @budget.lines.create!(account: @sales, month: Date.new(2025, 12, 1), amount: 77)
    @budget.lines.create!(account: @grants, month: Date.new(2026, 1, 1), amount: 88)   # not in the file: it goes

    changed = file_fixture("xero/budget.csv").read.sub('Sales (200),"1,000.00"', "Sales (200),750.00")
    result  = import(changed)

    assert_equal BigDecimal("750"), figure(@sales, 1)
    assert_nil figure(@grants, 1)
    assert_equal BigDecimal("77"), @budget.lines.find_by!(month: Date.new(2025, 12, 1)).amount
    assert_equal 15, @budget.lines.where(month: Date.new(2026, 1, 1)..Date.new(2026, 6, 1)).count
    assert_equal 15, result.created
  end

  test "a file with no Account row or no months is refused and nothing changes" do
    import
    assert_no_difference -> { @budget.lines.count } do
      assert_match(/no row starting "Account"/, import("Name,Jan-26\nSales (200),5\n").errors.first)
      assert_match(/no month columns/, import("Account,Total\nSales (200),5\n").errors.first)
    end
  end

  test "the plain layout, with nothing above the heading row, imports too" do
    result = import("*Account,Jan-26,Feb-26\nSales (200),10,20\n")
    assert_equal 2, result.created
    assert_equal BigDecimal("20"), figure(@sales, 2)
  end

  test "the export is the same layout, and importing it into another budget gives the same figures" do
    import
    csv = Budgets::CsvExport.new(Budgets::Grid.new(@budget, start: Date.new(2026, 1, 1), months: 6)).to_csv
    rows = CSV.parse(csv)

    assert_equal %w[Account Jan-26 Feb-26 Mar-26 Apr-26 May-26 Jun-26], rows.first
    assert_includes rows, [ "Sales (200)", "1000.00", "1200.00", "900.00", nil, nil, "2500.00" ]
    assert_includes rows, [ "Cost of materials (300)", "300.00", "300.00", "300.00", nil, nil, nil ]

    copy = @org.budgets.create!(name: "Copy")
    Imports::XeroBudgetService.new(csv, budget: copy).call
    assert_equal @budget.lines.order(:account_id, :month).pluck(:account_id, :month, :amount),
                 copy.lines.order(:account_id, :month).pluck(:account_id, :month, :amount)
  end
end
