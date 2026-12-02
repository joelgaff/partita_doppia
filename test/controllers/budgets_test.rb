require "test_helper"
require "csv"

# The Budget Manager: the list, the grid, import and export, and the two budget reports' pages.
class BudgetsTest < ActionDispatch::IntegrationTest
  include ActionView::RecordIdentifier

  setup do
    @org = organizations(:one)
    sign_in_as_launchpad_user(@org)
    Current.organization = @org
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "200")
    @hosting = Plutus::Expense.create!(tenant: @org, name: "Hosting", code: "400")
    @bank    = Plutus::Asset.create!(tenant: @org, name: "Bank", code: "100")
    @budget  = @org.budgets.create!(name: "Overall Budget")
    @budget.lines.create!(account: @sales,   month: Date.new(2026, 1, 1), amount: 1000)
    @budget.lines.create!(account: @sales,   month: Date.new(2026, 2, 1), amount: 1200)
    @budget.lines.create!(account: @hosting, month: Date.new(2026, 1, 1), amount: 100)
    Current.reset
  end

  def frame = "turbo-frame##{dom_id(@org, :report)}"

  test "Reports links to the budgets and both budget reports" do
    get reports_path
    assert_select "a[href=?]", reports_budgets_path
    assert_select "a[href=?]", reports_budget_summary_path
    assert_select "a[href=?]", reports_budget_variance_path
  end

  test "the list names each budget and offers a new one" do
    get reports_budgets_path
    assert_response :success
    assert_select "a[href=?]", edit_reports_budget_path(@budget), text: "Overall Budget"
    assert_select "a[href=?]", new_reports_budget_path
  end

  test "a new budget is named, then opens on its grid" do
    get new_reports_budget_path
    assert_select "form[action=?] input[name='budget[name]']", reports_budgets_path

    post reports_budgets_path, params: { budget: { name: "Summit 2027" } }
    made = @org.budgets.find_by!(name: "Summit 2027")
    assert_redirected_to edit_reports_budget_path(made)

    post reports_budgets_path, params: { budget: { name: "overall budget" } }
    assert_response :unprocessable_entity
    assert_select ".flash-alert", text: /Name has already been taken/
  end

  test "a budget can be for one tracking option" do
    north = @org.tracking_categories.create!(name: "Class", options_attributes: [ { name: "North" } ]).options.first
    get new_reports_budget_path
    assert_select "select[name='budget[tracking_option_id]'] option[value=?]", north.id.to_s, text: "Class: North"

    post reports_budgets_path, params: { budget: { name: "North", tracking_option_id: north.id } }
    assert_equal north, @org.budgets.find_by!(name: "North").tracking_option
  end

  test "the grid has a row an account by section, a cell a month, and totals" do
    get edit_reports_budget_path(@budget, start: "2026-01")
    assert_response :success
    assert_select "form[action=?][data-controller~=budget-grid]", reports_budget_path(@budget) do
      assert_select "input[name='budget[name]'][value='Overall Budget']"
      assert_select "th", text: "Jan 2026"
      assert_select "th", text: "Dec 2026"
      assert_select "tr.section td", text: "Income"
      assert_select "input[name=?][value='1000.00']", "cells[#{@sales.id}][2026-01]"
      assert_select "input[name=?][value='1200.00']", "cells[#{@sales.id}][2026-02]"
      assert_select "input[name=?]:not([value])", "cells[#{@sales.id}][2026-03]"
      assert_select "input[name=?][value='100.00']", "cells[#{@hosting.id}][2026-01]"
      assert_select "input[name^='cells[#{@bank.id}]']", false, "balance sheet accounts are not budgeted"
      assert_select "tr.grand-total td", text: "$900.00"      # January: 1,000 less 100
      assert_select "tr.grand-total td", text: "$2,100.00"    # the year
      assert_select "input[type=hidden][name=start][value='2026-01']"
    end
    assert_select "a[href=?]", edit_reports_budget_path(@budget, start: "2025-01"), text: /Earlier/
    assert_select "a[href=?]", edit_reports_budget_path(@budget, start: "2027-01"), text: /Later/
    assert_select "a[href=?]", reports_budget_path(@budget, format: :csv, start: "2026-01")
    assert_select "form[action=?] input[type=file][name=file]", reports_budget_import_path(@budget)
  end

  test "saving the grid creates, changes and clears cells, and can rename the budget" do
    patch reports_budget_path(@budget), params: { start: "2026-01", budget: { name: "Overall 2026" },
      cells: { @sales.id => { "2026-01" => "1,500", "2026-02" => "", "2026-03" => "900" } } }

    assert_redirected_to edit_reports_budget_path(@budget, start: "2026-01")
    assert_equal "Overall 2026", @budget.reload.name
    assert_equal [ [ Date.new(2026, 1, 1), 1500 ], [ Date.new(2026, 3, 1), 900 ] ],
                 @budget.lines.where(account: @sales).order(:month).pluck(:month, :amount).map { |m, a| [ m, a.to_i ] }
    assert_equal 1, @budget.lines.where(account: @hosting).count, "rows not sent are untouched"
  end

  test "an amount that can't be read saves nothing and shows the grid again with what was typed" do
    patch reports_budget_path(@budget), params: { start: "2026-01", cells: { @sales.id => { "2026-01" => "2000", "2026-02" => "plenty" } } }

    assert_response :unprocessable_entity
    assert_select ".flash-alert", text: /Sales, Feb 2026: "plenty" is not an amount/
    assert_select "input[name=?][value='plenty']", "cells[#{@sales.id}][2026-02]"
    assert_select "input[name=?][value='2000']", "cells[#{@sales.id}][2026-01]"
    assert_equal BigDecimal("1000"), @budget.lines.find_by!(account: @sales, month: Date.new(2026, 1, 1)).amount
  end

  test "a budget is deleted with its figures" do
    assert_difference -> { BudgetLine.count }, -3 do
      delete reports_budget_path(@budget)
    end
    assert_redirected_to reports_budgets_path
  end

  test "the export is Xero's layout for the months on the page" do
    get reports_budget_path(@budget, format: :csv, start: "2026-01")
    assert_response :success
    assert_match(/attachment; filename="overall-budget-2026-01\.csv"/, response.headers["Content-Disposition"])
    rows = CSV.parse(response.body)
    assert_equal "Account", rows.first.first
    assert_equal 13, rows.first.size
    assert_equal [ "Sales (200)", "1000.00", "1200.00" ], rows.second.first(3)
  end

  test "a budget's own address opens its grid" do
    get reports_budget_path(@budget)
    assert_redirected_to edit_reports_budget_path(@budget)
  end

  test "a Xero budget export uploads into the budget" do
    file = Rack::Test::UploadedFile.new(StringIO.new("Account,Mar-26,Apr-26\nSales (200),700,800\nGhosts (999),5,5\n"), "text/csv", original_filename: "budget.csv")
    post reports_budget_import_path(@budget), params: { file: file }

    assert_redirected_to edit_reports_budget_path(@budget, start: "2026-03")
    assert_equal BigDecimal("800"), @budget.lines.find_by!(account: @sales, month: Date.new(2026, 4, 1)).amount
    follow_redirect!
    assert_select ".flash", text: /2 figures imported/
    assert_select ".flash", text: /Ghosts \(999\): not in the chart of accounts/
  end

  test "an upload with no file, or one that is not a budget, changes nothing and says so" do
    post reports_budget_import_path(@budget)
    assert_redirected_to edit_reports_budget_path(@budget)
    file = Rack::Test::UploadedFile.new(StringIO.new("hello\nworld\n"), "text/csv", original_filename: "x.csv")
    post reports_budget_import_path(@budget), params: { file: file }
    follow_redirect!
    assert_select ".flash-alert", text: /no row starting/
    assert_equal 3, @budget.lines.count
  end

  test "a file too big to be a budget is refused unread, and a long list of problems is cut short" do
    big = Rack::Test::UploadedFile.new(StringIO.new("Account,Mar-26\n" + ("x" * 1_100_000)), "text/csv", original_filename: "big.csv")
    post reports_budget_import_path(@budget), params: { file: big }
    follow_redirect!
    assert_select ".flash-alert", text: /too large/

    rows = (1..40).map { |i| "Ghost #{i} (9#{i}),5" }.join("\n")
    file = Rack::Test::UploadedFile.new(StringIO.new("Account,Mar-26\nSales (200),700\n#{rows}\n"), "text/csv", original_filename: "budget.csv")
    post reports_budget_import_path(@budget), params: { file: file }
    follow_redirect!
    assert_select ".flash", text: /1 figure imported/
    assert_select ".flash", text: /Ghost 5 \(95\)/
    assert_select ".flash", text: /and 35 more/
    assert_select ".flash", text: /Ghost 6 /, count: 0
  end

  test "another organisation's budget is not found" do
    theirs = Organization.create!(name: "Elsewhere").budgets.create!(name: "Theirs")
    get edit_reports_budget_path(theirs)
    assert_response :not_found
    patch reports_budget_path(theirs), params: { budget: { name: "Mine" } }
    assert_response :not_found
    assert_equal "Theirs", theirs.reload.name
  end

  # ── The reports ──

  test "the budget summary page lays the budget out by month and exports it" do
    get reports_budget_summary_path(from: "2026-01-01", to: "2026-03-31")
    assert_response :success
    assert_select "form.report-toolbar select[name=budget_id] option[selected][value=?]", @budget.id.to_s, text: "Overall Budget"
    assert_select "form.report-toolbar select[name=budget_id] option[value='']", false
    assert_select "#{frame} .report-head", text: /Budget summary/
    assert_select "#{frame} .report-head", text: /Overall Budget/
    assert_select "#{frame} th", text: "Feb 2026"
    assert_select "#{frame} td", text: "$1,200.00"
    assert_select "#{frame} tr.grand-total td", text: "$2,100.00"

    get reports_budget_summary_path(from: "2026-01-01", to: "2026-03-31", format: :csv)
    assert_equal [ "", "Net income", "900.00", "1200.00", "0.00", "2100.00" ], CSV.parse(response.body).last.map(&:to_s)
    get reports_budget_summary_path(format: :pdf)
    assert_equal "application/pdf", response.media_type
  end

  test "the budget variance page sets actual against budget" do
    Current.organization = @org
    create_expense(@org, vendor: "Hostco", amount: 130, category: @hosting, bank_account: create_bank_account(@org, name: "Checking"), date: Date.new(2026, 1, 9))
    Current.reset

    get reports_budget_variance_path(from: "2026-01-01", to: "2026-01-31")
    assert_response :success
    assert_select "form.report-toolbar select[name=budget_id]"
    assert_select "form.report-toolbar select[name=basis]"
    assert_select "form.report-toolbar input[type=checkbox][name=ytd]"
    assert_select "#{frame} th", text: "Variance %"
    assert_select "#{frame} td.negative", text: "-$30.00"
    assert_select "#{frame} td", text: "-30.0%"
    assert_select "#{frame} td a[href*=general_ledger]", text: "$130.00"
    assert_select "#{frame} td a", text: "$100.00", count: 0

    get reports_budget_variance_path(from: "2026-01-01", to: "2026-01-31", format: :csv)
    assert_equal [ "400", "Hosting", "130.00", "100.00", "-30.00", "-30.0" ], CSV.parse(response.body).find { |r| r[1] == "Hosting" }
  end

  test "with no budget yet the budget reports say so and point at the manager" do
    @budget.destroy!
    [ reports_budget_summary_path, reports_budget_variance_path ].each do |path|
      get path
      assert_response :success
      assert_select "p.empty-state a[href=?]", new_reports_budget_path
      get "#{path}.csv"
      assert_response :not_found
    end
  end

  test "the profit and loss offers a budget column, and none by default" do
    get reports_profit_and_loss_path(from: "2026-01-01", to: "2026-01-31")
    assert_select "form.report-toolbar select[name=budget_id] option[selected][value='']", text: "None"
    assert_select "#{frame} th", text: "Budget", count: 0

    get reports_profit_and_loss_path(from: "2026-01-01", to: "2026-01-31", budget_id: @budget.id, zero_rows: "1")
    assert_select "#{frame} th", text: "Budget"
    assert_select "#{frame} td", text: "$1,000.00"
  end

  test "the budget reports can be saved, budget and all" do
    post reports_saved_reports_path, params: { saved_report: { report_type: "budget_variance", name: "Board pack" },
                                                options: { preset: "last_month", budget_id: @budget.id.to_s, ytd: "1" } }
    saved = @org.saved_reports.find_by!(name: "Board pack")
    assert_redirected_to reports_budget_variance_path(preset: "last_month", ytd: "1", budget_id: @budget.id.to_s, saved: saved.id)
    assert_equal "Budget variance", saved.kind
    assert SavedReport::TYPES.key?("budget_summary")
  end
end
