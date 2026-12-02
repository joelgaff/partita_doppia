require "application_system_test_case"

# The Budget Manager's grid in a real browser: totals follow the typing, the
# row tools fill to the right, and Save keeps what is on the page.
class BudgetGridTest < ApplicationSystemTestCase
  setup do
    @org = organizations(:one)
    Current.organization = @org
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Timing Services", code: "4100")
    @hosting = Plutus::Expense.create!(tenant: @org, name: "Web Hosting", code: "6820")
    @budget  = @org.budgets.create!(name: "Overall Budget")
    @budget.lines.create!(account: @sales, month: Date.new(2026, 1, 1), amount: 1000)
    @budget.lines.create!(account: @hosting, month: Date.new(2026, 1, 1), amount: 100)
    sign_in_as_launchpad_user(@org)
  end

  def cell(account, month) = find("input[name='cells[#{account.id}][2026-#{format('%02d', month)}]']")
  def row(account) = find("tr[data-budget-grid-target=row]", text: account.name)

  test "typing a figure moves the row, section and net totals, and Save keeps it" do
    visit "/reports/budgets/#{@budget.id}/edit?start=2026-01"
    assert_selector "tr.grand-total td", text: "$900.00", count: 2   # January, and the year

    cell(@sales, 2).fill_in with: "2,500"
    within(row(@sales)) { assert_selector "[data-budget-grid-target=rowTotal]", text: "$3,500.00" }
    assert_selector "[data-budget-grid-target=sectionTotal][data-section=income][data-m='1']", text: "$2,500.00"
    assert_selector "[data-budget-grid-target=netTotal]", text: "$3,400.00"

    click_on "Save"
    assert_text "Saved: 1 figure changed."
    assert_equal BigDecimal("2500"), @budget.lines.find_by!(account: @sales, month: Date.new(2026, 2, 1)).amount
    assert_equal "2500.00", cell(@sales, 2).value
  end

  test "the arrow copies a figure across the months to its right" do
    visit "/reports/budgets/#{@budget.id}/edit?start=2026-01"
    cell(@hosting, 3).fill_in with: "150"
    within(row(@hosting)) { click_on "→" }

    assert_equal "100.00", cell(@hosting, 1).value, "months before the cell are left alone"
    assert_equal "", cell(@hosting, 2).value
    assert_equal %w[150.00] * 9, (4..12).map { |m| cell(@hosting, m).value }
    within(row(@hosting)) { assert_selector "[data-budget-grid-target=rowTotal]", text: "$1,600.00" }
  end

  test "a percent grows the figure month on month" do
    visit "/reports/budgets/#{@budget.id}/edit?start=2026-01"
    cell(@sales, 1).click
    within(row(@sales)) do
      find("[data-budget-grid-target=percent]").fill_in with: "10"
      click_on "+%"
    end

    assert_equal %w[1100.00 1210.00 1331.00], (2..4).map { |m| cell(@sales, m).value }
  end

  test "on a phone one month shows at a time, chosen from the picker" do
    on_phone
    visit "/reports/budgets/#{@budget.id}/edit?start=2026-01"
    select "Mar 2026", from: "Month"

    assert_selector "th", text: "MAR 2026", visible: true
    assert_no_selector "th", text: "JAN 2026", visible: true
    assert cell(@sales, 3).visible?
    assert_fits_viewport("budget grid")
  end
end
