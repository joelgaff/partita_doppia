require "test_helper"
require "csv"

class BankReportPagesTest < ActionDispatch::IntegrationTest
  include ActionView::RecordIdentifier

  setup do
    @org = organizations(:one)
    sign_in_as_launchpad_user(@org)
    Current.organization = @org
    @bank    = create_bank_account(@org, name: "Checking", code: "100")
    @savings = create_bank_account(@org, name: "Savings", code: "101", kind: "savings")
    @hosting = Plutus::Expense.create!(tenant: @org, name: "Hosting", code: "400")
    @matched = create_expense(@org, vendor: "Hostco", amount: 250, category: @hosting, bank_account: @bank, date: Date.new(2026, 3, 12))
    @cheque  = create_expense(@org, vendor: "Hostco", amount: 75, category: @hosting, bank_account: @bank, date: Date.new(2026, 3, 28))
    line = @org.bank_transactions.create!(bank_account: @bank, posted_on: Date.new(2026, 3, 12), amount: -250, description: "HOSTCO 0312")
    line.update!(document: @matched)
    line.refresh_status!
    @org.bank_transactions.create!(bank_account: @bank, posted_on: Date.new(2026, 3, 20), amount: -12, description: "SERVICE FEE A1")
    @org.bank_transactions.create!(bank_account: @bank, posted_on: Date.new(2026, 3, 20), amount: -12, description: "SERVICE FEE B2")
    Current.reset
  end

  def frame = "turbo-frame##{dom_id(@org, :report)}"

  test "Reports links to the three bank reports, and the reconcile page to the reconciliation" do
    get reports_path
    [ reports_bank_summary_path, reports_bank_reconciliation_path, reports_duplicate_statement_lines_path ].each { |path| assert_select "main a[href=?]", path }
    get bank_transactions_path
    assert_select "a[href=?]", reports_bank_reconciliation_path, text: /Reconciliation report/
  end

  test "the bank summary lists each account, and a figure opens its transactions" do
    get reports_bank_summary_path(from: "2026-03-01", to: "2026-03-31")
    assert_select "#{frame} .report-head", text: /Bank summary/
    assert_select "#{frame} td", text: "Checking"
    assert_select "#{frame} td.num a[href=?]", reports_general_ledger_path(account_id: @bank.account_id, from: "2026-03-01", to: "2026-03-31"), text: "$325.00"
    get reports_bank_summary_path(from: "2026-03-01", to: "2026-03-31", format: :csv)
    assert_equal [ "", "Total", "0.00", "0.00", "325.00", "-325.00" ], CSV.parse(response.body).last.map(&:to_s)
  end

  test "the reconciliation report takes an account, a date and a statement balance, and shows the difference" do
    get reports_bank_reconciliation_path(bank_account_id: @bank.id, as_of: "2026-03-31")
    assert_response :success
    assert_select "form.report-toolbar" do
      assert_select "select[name=bank_account_id] option[selected][value=?]", @bank.id.to_s, text: /Checking/
      assert_select "input[name=statement_balance]"
      assert_select "input[type=checkbox][name=detail]"
    end
    assert_select "#{frame} .report-head", text: /100 Checking · As at Mar 31, 2026/
    assert_select "#{frame} td", text: "Plus outstanding payments"
    assert_select "#{frame} td", text: "Statement balance (imported lines added up)"
    assert_select "#{frame} tr.grand-total td.num", text: "$0.00"
    assert_select "#{frame} .report-ok", text: /agree/

    get reports_bank_reconciliation_path(bank_account_id: @bank.id, as_of: "2026-03-31", statement_balance: "-300", detail: "1")
    assert_select "input[name=statement_balance][value='-300']"
    assert_select "input[type=checkbox][name=detail][checked]"
    assert_select "#{frame} tr.grand-total td.negative", text: "-$26.00"
    assert_select "#{frame} .notice", text: /differ by \$26\.00/
    assert_select "#{frame} tr.section td", text: "Outstanding payments"
    assert_select "#{frame} td a[href=?]", expense_path(@cheque), text: "Expense · Hostco"
    assert_select "#{frame} a[href=?]", reports_bank_reconciliation_path(bank_account_id: @bank.id, to: "2026-03-31", statement_balance: "-300", detail: "1", format: :csv), text: "CSV"

    get reports_bank_reconciliation_path(bank_account_id: @bank.id, as_of: "2026-03-31", format: :csv)
    assert_equal [ "", "Difference", "", "0.00" ], CSV.parse(response.body).last.map(&:to_s)
    get reports_bank_reconciliation_path(format: :pdf)
    assert_equal "application/pdf", response.media_type
  end

  test "with no bank account the reconciliation says so" do
    Current.organization = @org
    @org.bank_transactions.destroy_all
    Document.where(organization: @org).each { |d| Ledger.reset_for(d); d.destroy! }
    @org.bank_accounts.destroy_all
    get reports_bank_reconciliation_path
    assert_select "p.empty-state"
    get reports_bank_reconciliation_path(format: :csv)
    assert_response :not_found
  end

  test "another organisation's bank account is never reported on" do
    theirs = create_bank_account(Organization.create!(name: "Elsewhere"), name: "Theirs")
    get reports_bank_reconciliation_path(bank_account_id: theirs.id)
    assert_select "#{frame} .report-head", text: /Checking/
  end

  test "the duplicates page groups look-alike lines and points at Reconcile" do
    get reports_duplicate_statement_lines_path(from: "2026-03-01", to: "2026-03-31")
    assert_select "#{frame} tr.section td", text: /Checking · Mar 20, 2026 · service/
    assert_select "#{frame} td", text: "SERVICE FEE A1"
    assert_select "#{frame} a[href=?]", bank_transactions_path
  end

  test "each has a title and can be saved with its account" do
    { reports_bank_summary_path => "Bank summary", reports_bank_reconciliation_path => "Bank reconciliation",
      reports_duplicate_statement_lines_path => "Duplicate statement lines" }.each do |path, title|
      get path
      assert_select "title", text: /\A#{title}/
    end
    post reports_saved_reports_path, params: { saved_report: { report_type: "bank_reconciliation", name: "Checking rec" },
                                                options: { bank_account_id: @bank.id.to_s, detail: "1" } }
    saved = @org.saved_reports.find_by!(name: "Checking rec")
    assert_redirected_to reports_bank_reconciliation_path(bank_account_id: @bank.id.to_s, detail: "1", saved: saved.id)
  end
end
