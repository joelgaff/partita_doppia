require "test_helper"
require "csv"

# The pages of the ledger reports added beside Account transactions.
class LedgerReportPagesTest < ActionDispatch::IntegrationTest
  include ActionView::RecordIdentifier

  setup do
    @org = organizations(:one)
    sign_in_as_launchpad_user(@org)
    Current.organization = @org
    @bank    = create_bank_account(@org, name: "Bank", code: "100")
    @ar      = Plutus::Asset.create!(tenant: @org, name: "AR", code: "120")
    @capital = Plutus::Equity.create!(tenant: @org, name: "Owner capital", code: "900")
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "200")
    @hosting = Plutus::Expense.create!(tenant: @org, name: "Hosting", code: "400")
    @invoice = create_invoice(@org, client_name: "Acme", amount: 1000, receivable: @ar, revenue: @sales, date: Date.new(2026, 3, 5))
    @invoice.payments.create!(organization: @org, amount: 400, paid_on: Date.new(2026, 3, 9), bank_account: @bank)
    @expense = create_expense(@org, vendor: "Hostco", amount: 300, category: @hosting, bank_account: @bank, date: Date.new(2026, 3, 12))
    Current.reset
  end

  def frame = "turbo-frame##{dom_id(@org, :report)}"
  def march = { from: "2026-03-01", to: "2026-03-31" }

  test "Reports links to each of them (Account transactions is in the sidebar)" do
    get reports_path
    [ reports_general_ledger_summary_path, reports_account_summary_path, reports_journal_report_path,
      reports_equity_summary_path, reports_ledger_exceptions_path ].each { |path| assert_select "main a[href=?]", path }
  end

  test "the general ledger summary lists accounts by kind, and a movement opens its transactions" do
    get reports_general_ledger_summary_path(march)
    assert_response :success
    assert_select "#{frame} .report-head", text: /General ledger summary/
    assert_select "#{frame} tr.section td", text: "Assets"
    assert_select "#{frame} td.num a[href=?]", reports_general_ledger_path(account_id: @sales.id, from: "2026-03-01", to: "2026-03-31"), text: "$1,000.00", count: 2
    assert_select "form.report-toolbar input[type=checkbox][name=zero_rows]"

    get reports_general_ledger_summary_path(march.merge(format: :csv))
    assert_equal [ "", "Totals", "", "1700.00", "1700.00", "", "" ], CSV.parse(response.body).last.map(&:to_s)
  end

  test "the account summary takes an account and shows it by month" do
    get reports_account_summary_path(account_id: @bank.account.id, from: "2026-02-01", to: "2026-04-30")
    assert_select "form.report-toolbar select[name=account_id] option[selected][value=?]", @bank.account.id.to_s
    assert_select "#{frame} .report-head", text: /100 Bank/
    assert_select "#{frame} td", text: "Mar 2026"
    assert_select "#{frame} td.num", text: "$100.00", minimum: 2   # March's net movement and closing

    get reports_account_summary_path(account_id: @bank.account.id, from: "2026-02-01", to: "2026-04-30", format: :csv)
    assert_equal [ "Mar 2026", "0.00", "400.00", "300.00", "100.00", "100.00" ], CSV.parse(response.body)[2]
  end

  test "the journal report lists entries, opens the document behind each and narrows by source" do
    get reports_journal_report_path(march)
    assert_select "form.report-toolbar select[name=source] option", text: "Payment"
    assert_select "#{frame} tr.section", 3
    assert_select "#{frame} tr.section a[href=?]", invoice_path(@invoice), count: 2   # the invoice and its payment
    assert_select "#{frame} tr.section a[href=?]", expense_path(@expense)

    get reports_journal_report_path(march.merge(source: "Payment"))
    assert_select "form.report-toolbar select[name=source] option[selected]", text: "Payment"
    assert_select "#{frame} tr.section", 1
    assert_select "#{frame} a[href=?]", reports_journal_report_path(from: "2026-03-01", to: "2026-03-31", source: "Payment", format: :csv)
  end

  test "the owner's equity summary and the exceptions report have pages and exports" do
    get reports_equity_summary_path(march)
    assert_select "#{frame} td", text: "Current year earnings"
    assert_select "#{frame} tr.grand-total td.num", text: "$700.00", count: 2

    get reports_ledger_exceptions_path(as_of: "2026-04-20")
    assert_select "#{frame} .report-head", text: /General ledger exceptions/
    assert_select "#{frame} td", text: /Nothing unusual/
    [ reports_equity_summary_path(format: :pdf), reports_ledger_exceptions_path(format: :csv), reports_journal_report_path(format: :pdf),
      reports_general_ledger_summary_path(format: :pdf), reports_account_summary_path(format: :pdf) ].each do |path|
      get path
      assert_response :success, path
    end
  end

  test "each has a title of its own and can be saved" do
    { reports_general_ledger_summary_path => "General ledger summary", reports_account_summary_path => "Account summary",
      reports_journal_report_path => "Journal report", reports_equity_summary_path => "Owner's equity summary",
      reports_ledger_exceptions_path => "General ledger exceptions" }.each do |path, title|
      get path
      assert_select "title", text: /\A#{Regexp.escape(title)}/
    end
    %w[general_ledger_summary account_summary journal_report equity_summary ledger_exceptions].each { |type| assert SavedReport::TYPES.key?(type), type }

    post reports_saved_reports_path, params: { saved_report: { report_type: "account_summary", name: "Bank by month" },
                                                options: { preset: "last_month", account_id: @bank.account.id.to_s } }
    saved = @org.saved_reports.find_by!(name: "Bank by month")
    assert_redirected_to reports_account_summary_path(preset: "last_month", account_id: @bank.account.id.to_s, saved: saved.id)
  end
end
