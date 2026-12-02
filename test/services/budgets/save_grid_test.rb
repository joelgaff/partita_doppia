require "test_helper"

class Budgets::SaveGridTest < ActiveSupport::TestCase
  setup do
    @org = organizations(:one)
    Current.organization = @org
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "200")
    @hosting = Plutus::Expense.create!(tenant: @org, name: "Hosting", code: "400")
    @budget  = @org.budgets.create!(name: "Overall Budget")
    @budget.lines.create!(account: @sales, month: Date.new(2026, 1, 1), amount: 100)
    @budget.lines.create!(account: @sales, month: Date.new(2026, 2, 1), amount: 200)
  end

  def save(cells) = Budgets::SaveGrid.new(@budget, cells).call
  def figure(account, month) = @budget.lines.find_by(account: account, month: Date.new(2026, month, 1))&.amount

  test "it adds new cells, changes ones that differ and leaves the rest alone" do
    untouched = @budget.lines.find_by!(month: Date.new(2026, 1, 1)).updated_at
    result = save(@sales.id.to_s => { "2026-01" => "100.00", "2026-02" => "250", "2026-03" => "1,300.50" },
                  @hosting.id.to_s => { "2026-01" => "$40" })

    assert result.ok?
    assert_equal [ 2, 1, 0 ], [ result.created, result.updated, result.removed ]
    assert_equal BigDecimal("100"),     figure(@sales, 1)
    assert_equal BigDecimal("250"),     figure(@sales, 2)
    assert_equal BigDecimal("1300.50"), figure(@sales, 3)
    assert_equal BigDecimal("40"),      figure(@hosting, 1)
    assert_equal untouched, @budget.lines.find_by!(month: Date.new(2026, 1, 1)).updated_at
  end

  test "a cell set to blank is removed; a cell left out of the grid is kept" do
    result = save(@sales.id.to_s => { "2026-01" => "" })

    assert_equal 1, result.removed
    assert_nil figure(@sales, 1)
    assert_equal BigDecimal("200"), figure(@sales, 2), "February was not on the page"
  end

  test "a zero is a figure, not a blank" do
    save(@sales.id.to_s => { "2026-01" => "0" })
    assert_equal BigDecimal("0"), figure(@sales, 1)
  end

  test "one unreadable amount saves nothing and says which cell" do
    result = save(@sales.id.to_s => { "2026-01" => "999", "2026-02" => "lots" })

    assert_not result.ok?
    assert_equal [ "Sales, Feb 2026: \"lots\" is not an amount" ], result.errors
    assert_equal BigDecimal("100"), figure(@sales, 1)
  end

  test "accounts of another organisation and months that are not months are refused" do
    theirs = Plutus::Revenue.create!(tenant: Organization.create!(name: "Elsewhere"), name: "Sales")
    assert_not save(theirs.id.to_s => { "2026-01" => "5" }).ok?
    assert_not save(@sales.id.to_s => { "soon" => "5" }).ok?
    assert_equal 2, @budget.lines.count
  end

  test "a grid of more months than any page shows is refused whole" do
    months = (0...40).to_h { |i| [ (Date.new(2026, 1, 1) >> i).strftime("%Y-%m"), "5" ] }
    result = save(@sales.id.to_s => months)
    assert_not result.ok?
    assert_match(/more months than a budget page holds/, result.errors.first)
    assert_equal 2, @budget.lines.count
  end
end
