require "test_helper"
require "csv"

# Save as: a report kept under a name with its settings, listed on the Reports page.
class SavedReportsTest < ActionDispatch::IntegrationTest
  include ActionView::RecordIdentifier

  setup do
    @org = organizations(:one)
    sign_in_as_launchpad_user(@org)
    Current.organization = @org
    @bank    = create_bank_account(@org, name: "Bank")
    @ar      = Plutus::Asset.create!(tenant: @org, name: "AR", code: "120")
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "200")
    @hosting = Plutus::Expense.create!(tenant: @org, name: "Hosting", code: "400")
    create_invoice(@org, client_name: "Acme", amount: 1000, receivable: @ar, revenue: @sales, date: Date.new(2026, 3, 5))
    create_expense(@org, vendor: "Hostco", amount: 300, category: @hosting, bank_account: @bank, date: Date.new(2026, 3, 12))
    Current.reset
  end

  def march = { from: "2026-03-01", to: "2026-03-31" }
  def saved(**attrs) = @org.saved_reports.create!({ name: "March review", report_type: "profit_and_loss", options: march.stringify_keys.merge("compare_count" => "1") }.merge(attrs))

  test "a report page offers Save as, carrying its settings" do
    get reports_profit_and_loss_path(march.merge(compare_count: "1"))
    assert_select "form[action=?][method=post]", reports_saved_reports_path do
      assert_select "input[type=hidden][name='saved_report[report_type]'][value=profit_and_loss]"
      assert_select "input[type=hidden][name='options[from]'][value='2026-03-01']"
      assert_select "input[type=hidden][name='options[compare_count]'][value='1']"
      assert_select "input[type=text][name='saved_report[name]'][required]"
      assert_select "input[type=submit][value='Save as']"
    end
  end

  test "saving keeps the settings and opens the saved report" do
    assert_difference -> { @org.saved_reports.count }, 1 do
      post reports_saved_reports_path, params: { saved_report: { report_type: "profit_and_loss", name: "March review" },
                                                 options: march.merge(compare_count: "1", show_codes: "0") }
    end
    report = @org.saved_reports.sole
    assert_equal({ "from" => "2026-03-01", "to" => "2026-03-31", "compare_count" => "1", "show_codes" => "0" }, report.options)
    assert_redirected_to reports_profit_and_loss_path(report.run_params)
    follow_redirect!
    assert_select ".report-head h2", text: "March review"
    assert_select ".report-head", text: /Profit and loss/
  end

  test "a general ledger is saved with its account" do
    post reports_saved_reports_path, params: { saved_report: { report_type: "general_ledger", name: "Sales ledger" }, options: { account_id: @sales.id, preset: "last_month" } }
    report = @org.saved_reports.sole
    assert_redirected_to reports_general_ledger_path("preset" => "last_month", "account_id" => @sales.id.to_s, "saved" => report.id)
  end

  test "a name already in use is refused and the report stays as it was" do
    saved
    assert_no_difference -> { SavedReport.count } do
      post reports_saved_reports_path, params: { saved_report: { report_type: "profit_and_loss", name: "March review" }, options: march }
    end
    assert_redirected_to reports_profit_and_loss_path("from" => "2026-03-01", "to" => "2026-03-31")
    assert_match(/Name has already been taken/, flash[:alert])
  end

  test "a report that doesn't exist can't be saved" do
    post reports_saved_reports_path, params: { saved_report: { report_type: "horoscope", name: "x" } }
    assert_redirected_to reports_path
    assert_equal 0, SavedReport.count
  end

  test "opening a saved report runs its report with its settings" do
    report = saved
    get reports_saved_report_path(report)
    assert_redirected_to reports_profit_and_loss_path("from" => "2026-03-01", "to" => "2026-03-31", "compare_count" => "1", "saved" => report.id)
    follow_redirect!
    assert_select "table.report-table thead th", text: "Feb 2026"
    assert_select "a[href=?]", edit_reports_saved_report_path(report), text: "Edit"
  end

  test "a saved report run with other settings can be saved over, or saved as another" do
    report = saved
    get reports_profit_and_loss_path(march.merge(compare_count: "3", saved: report.id))
    assert_select "form[action=?] input[name=_method][value=patch]", reports_saved_report_path(report)
    assert_select "form[action=?] input[type=submit][value='Save changes']", reports_saved_report_path(report)
    assert_select "form[action=?] input[type=submit][value='Save as']", reports_saved_reports_path

    patch reports_saved_report_path(report), params: { options: march.merge(compare_count: "3") }
    assert_equal "3", report.reload.options["compare_count"]
    assert_redirected_to reports_profit_and_loss_path(report.run_params)
  end

  test "editing renames, favourites and hides sections" do
    report = saved
    get edit_reports_saved_report_path(report)
    assert_response :success
    assert_select "input[name='saved_report[name]'][value='March review']"
    assert_select "input[type=checkbox][name='saved_report[favorite]']"
    assert_select "input[type=checkbox][name='saved_report[shown_sections][]'][value=Income][checked]"
    assert_select "input[type=checkbox][name='saved_report[shown_sections][]'][value='Operating expenses'][checked]"

    patch reports_saved_report_path(report), params: { saved_report: { name: "Income only", favorite: "1", shown_sections: [ "", "Income" ] } }
    report.reload
    assert_equal [ "Income only", true, [ "Cost of goods sold", "Operating expenses", "Other income", "Other expenses" ] ], [ report.name, report.favorite, report.hidden_sections ]
    assert_equal "1", report.options["compare_count"], "the settings are untouched"

    follow_redirect!
    assert_select ".report-head h2", text: "Income only"
    assert_select "tr.section td", text: "Income"
    assert_select "tr.section td", text: "Operating expenses", count: 0
    assert_select "tr.subtotal td", text: "Total operating expenses", count: 0
    assert_select "tr.grand-total td", text: "Net profit"
  end

  test "a blank name is refused on edit" do
    report = saved
    patch reports_saved_report_path(report), params: { saved_report: { name: " " } }
    assert_response :unprocessable_entity
    assert_equal "March review", report.reload.name
  end

  test "the exports of a saved report carry its name and layout" do
    report = saved(hidden_sections: [ "Operating expenses" ])
    get reports_profit_and_loss_path(report.run_params.merge(format: :csv))
    assert_match(/march-review-mar-2026\.csv/, response.headers["Content-Disposition"])
    assert_not_includes CSV.parse(response.body).map { |r| r[1] }, "Hosting"
  end

  test "deleting removes it" do
    report = saved
    delete reports_saved_report_path(report)
    assert_redirected_to reports_path
    assert_equal 0, SavedReport.count
  end

  test "the Reports page lists favourites first and every custom report" do
    saved
    star = saved(name: "Board balance sheet", report_type: "balance_sheet", options: {}, favorite: true)
    get reports_path
    assert_select "section.report-favorites a[href=?]", reports_saved_report_path(star), text: /Board balance sheet/
    assert_select "section.report-favorites a", text: /March review/, count: 0
    assert_select "section.report-custom tr", 2
    assert_select "section.report-custom tr##{dom_id(star)} td", text: "Balance sheet"

    SavedReport.destroy_all
    get reports_path
    assert_select "section.report-favorites", 0
    assert_select "section.report-custom", 0
  end

  test "another organisation's saved reports can't be opened, changed or applied" do
    theirs = Organization.create!(name: "Elsewhere").saved_reports.create!(name: "Theirs", report_type: "profit_and_loss")
    get reports_saved_report_path(theirs)
    assert_response :not_found
    patch reports_saved_report_path(theirs), params: { saved_report: { name: "Mine now" } }
    assert_response :not_found
    delete reports_saved_report_path(theirs)
    assert_response :not_found
    assert_equal "Theirs", theirs.reload.name

    get reports_profit_and_loss_path(saved: theirs.id)
    assert_response :success
    assert_select ".report-head h2", text: "Profit and loss"
  end

  test "a saved report of one kind isn't applied to another kind's page" do
    report = saved
    get reports_trial_balance_path(saved: report.id)
    assert_select ".report-head h2", text: "Trial balance"
  end
end
