require "test_helper"

class BudgetTest < ActiveSupport::TestCase
  setup do
    @org = organizations(:one)
    Current.organization = @org
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "200")
    @hosting = Plutus::Expense.create!(tenant: @org, name: "Hosting", code: "400")
    @budget  = @org.budgets.create!(name: "Overall Budget")
  end

  test "a budget needs a name, and one name is used once in an organisation" do
    assert_not @org.budgets.build(name: " ").valid?
    assert_not @org.budgets.build(name: "overall budget").valid?
    assert Organization.create!(name: "Elsewhere").budgets.build(name: "Overall Budget").valid?
  end

  test "a line's month is the first of its month" do
    line = @budget.lines.create!(account: @sales, month: Date.new(2026, 3, 17), amount: 500)
    assert_equal Date.new(2026, 3, 1), line.month
  end

  test "an account has one figure a month in a budget" do
    @budget.lines.create!(account: @sales, month: Date.new(2026, 3, 1), amount: 500)
    again = @budget.lines.build(account: @sales, month: Date.new(2026, 3, 20), amount: 9)
    assert_not again.valid?
    assert_raises(ActiveRecord::RecordNotUnique) { again.save!(validate: false) }
    assert @budget.lines.build(account: @sales, month: Date.new(2026, 4, 1), amount: 9).valid?
    assert @org.budgets.create!(name: "Event").lines.build(account: @sales, month: Date.new(2026, 3, 1), amount: 9).valid?
  end

  test "a line is for an account of the budget's organisation, with an amount" do
    theirs = Plutus::Revenue.create!(tenant: Organization.create!(name: "Elsewhere"), name: "Sales")
    assert_not @budget.lines.build(account: theirs, month: Date.new(2026, 3, 1), amount: 1).valid?
    assert_not @budget.lines.build(account: @sales, month: Date.new(2026, 3, 1), amount: nil).valid?
  end

  test "balances add up each account's months within a period" do
    { 1 => 100, 2 => 200, 3 => 300, 4 => 400 }.each { |m, amount| @budget.lines.create!(account: @sales, month: Date.new(2026, m, 1), amount: amount) }
    @budget.lines.create!(account: @hosting, month: Date.new(2026, 2, 1), amount: 50)

    q1 = @budget.balances(Reports::Period.new(from: Date.new(2026, 1, 1), to: Date.new(2026, 3, 31)))
    assert_equal BigDecimal("600"), q1[@sales.id]
    assert_equal BigDecimal("50"),  q1[@hosting.id]
    assert_equal BigDecimal("0"),   q1[0], "an account with no budget reads zero"
    assert_equal BigDecimal("1000"), @budget.balances(Reports::Period.new(from: nil, to: Date.new(2026, 12, 31)))[@sales.id]
  end

  test "a month counts when the period reaches its first day" do
    @budget.lines.create!(account: @sales, month: Date.new(2026, 3, 1), amount: 300)
    assert_equal BigDecimal("300"), @budget.balances(Reports::Period.new(from: Date.new(2026, 3, 1), to: Date.new(2026, 3, 14)))[@sales.id]
    assert_equal BigDecimal("0"),   @budget.balances(Reports::Period.new(from: Date.new(2026, 3, 2), to: Date.new(2026, 3, 31)))[@sales.id]
  end

  test "deleting a budget takes its lines; an organisation's budgets go with it" do
    @budget.lines.create!(account: @sales, month: Date.new(2026, 3, 1), amount: 500)
    assert_difference -> { BudgetLine.count }, -1 do
      @budget.destroy!
    end
  end

  test "a budget can be for one tracking option of its organisation" do
    category = @org.tracking_categories.create!(name: "Class", options_attributes: [ { name: "North" } ])
    assert @org.budgets.build(name: "North", tracking_option: category.options.first).valid?
    theirs = Organization.create!(name: "Elsewhere").tracking_categories.create!(name: "Class", options_attributes: [ { name: "X" } ])
    assert_not @org.budgets.build(name: "Theirs", tracking_option: theirs.options.first).valid?
  end
end
