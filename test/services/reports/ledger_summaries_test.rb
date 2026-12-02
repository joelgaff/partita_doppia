require "test_helper"

# General ledger summary, account summary, trial balance over a range and the
# owner's equity summary: the ledger by account rather than by posting.
class Reports::LedgerSummariesTest < ActiveSupport::TestCase
  TODAY = Date.new(2026, 4, 20)

  setup do
    @org = organizations(:one)
    Current.organization = @org
    @bank    = create_bank_account(@org, name: "Bank", code: "100")
    @ar      = Plutus::Asset.create!(tenant: @org, name: "AR", code: "120")
    @ap      = Plutus::Liability.create!(tenant: @org, name: "AP", code: "300")
    @capital = Plutus::Equity.create!(tenant: @org, name: "Owner capital", code: "900")
    @draws   = Plutus::Equity.create!(tenant: @org, name: "Owner drawings", code: "910")
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "200")
    @hosting = Plutus::Expense.create!(tenant: @org, name: "Hosting", code: "400")
    @idle    = Plutus::Expense.create!(tenant: @org, name: "Never used", code: "499")

    journal Date.new(2025, 7, 1), @bank.account, @capital, 5000
    create_invoice(@org, client_name: "Acme", amount: 600, receivable: @ar, revenue: @sales, date: Date.new(2025, 11, 5))
    create_expense(@org, vendor: "Hostco", amount: 100, category: @hosting, bank_account: @bank, date: Date.new(2025, 12, 5))
    inv = create_invoice(@org, client_name: "Acme", amount: 1000, receivable: @ar, revenue: @sales, date: Date.new(2026, 1, 15))
    inv.payments.create!(organization: @org, amount: 400, paid_on: Date.new(2026, 2, 10), bank_account: @bank)
    create_expense(@org, vendor: "Hostco", amount: 250, category: @hosting, bank_account: @bank, date: Date.new(2026, 2, 12))
    create_bill(@org, vendor: "Hostco", amount: 80, category: @hosting, payable: @ap, date: Date.new(2026, 3, 8))
    journal Date.new(2026, 3, 20), @draws, @bank.account, 300
    create_invoice(@org, client_name: "Acme", amount: 999, receivable: @ar, revenue: @sales, date: Date.new(2026, 5, 1))   # after the range
  end

  # ── General ledger summary ──

  test "the ledger summary gives each account its opening balance, debits, credits, net movement and closing balance" do
    table = gl_summary(from: "2026-01-01", to: "2026-03-31").to_table

    assert_equal "General ledger summary", table.title
    assert_equal [ "Code", "Account", "Opening", "Debit", "Credit", "Net movement", "Closing" ], table.columns.map(&:label)
    assert_equal [ 4900, 400, 550, -150, 4750 ], figures(table, "Bank")
    assert_equal [ 600, 1000, 400, 600, 1200 ],  figures(table, "AR")
    assert_equal [ 0, 0, 80, 80, 80 ],           figures(table, "AP")
    assert_equal [ 600, 0, 1000, 1000, 1600 ],   figures(table, "Sales")
    assert_equal [ 100, 330, 0, 330, 430 ],      figures(table, "Hosting")
    assert_equal [ 0, 300, 0, -300, -300 ],      figures(table, "Owner drawings"), "a debit takes an equity account down"
    assert_equal %w[Assets Liabilities Equity Revenue Expenses], table.sections
    assert_not_includes table.rows.map { |r| r.cells[1] }, "Never used"
  end

  test "total debits equal total credits, and closing balances are the balance sheet's and the profit and loss's" do
    report = gl_summary(from: "2026-01-01", to: "2026-03-31")
    total  = report.to_table.rows.last
    assert_equal [ :total, "Totals" ], [ total.kind, total.cells[1] ]
    assert_equal total.cells[3], total.cells[4]
    assert_equal BigDecimal("2030"), total.cells[3]

    sheet = Reports::BalanceSheet.new(organization: @org, as_of: Date.new(2026, 3, 31))
    assert_equal sheet.asset_rows.to_h { |r| [ r.account.name, r.amount ] }, { "Bank" => 4750, "AR" => 1200 }.transform_values { |v| BigDecimal(v) }
    pnl = Reports::ProfitAndLoss.new(organization: @org, from: Date.new(2026, 1, 1), to: Date.new(2026, 3, 31))
    assert_equal pnl.total_revenue,  BigDecimal(figures(report.to_table, "Sales")[3])
    assert_equal pnl.total_expenses, BigDecimal(figures(report.to_table, "Hosting")[3])
  end

  test "accounts with nothing in them show when asked for; movement figures link to the period's transactions" do
    table = gl_summary(from: "2026-01-01", to: "2026-03-31", zero_rows: "1").to_table
    assert_includes table.rows.map { |r| r.cells[1] }, "Never used"
    assert_equal @bank.account, table.rows.find { |r| r.cells[1] == "Bank" }.account
    assert_equal [ false, true, true, true, false ], table.columns.drop(2).map { |c| c.source&.period.present? }
  end

  # ── Account summary ──

  test "the account summary is one account month by month, each closing balance the next month's opening" do
    table = Reports::AccountSummary.new(organization: @org, account: @bank.account, options: options(from: "2026-01-01", to: "2026-04-30")).to_table

    assert_equal "Account summary", table.title
    assert_equal "100 Bank · Jan 1 – Apr 30, 2026", table.subtitle
    assert_equal [ "Month", "Opening", "Debit", "Credit", "Net movement", "Closing" ], table.columns.map(&:label)
    months = table.rows.select { |r| r.kind == :row }
    assert_equal [ "Jan 2026", "Feb 2026", "Mar 2026", "Apr 2026" ], months.map { |r| r.cells.first }
    assert_equal [ [ 4900, 0, 0, 0, 4900 ], [ 4900, 400, 250, 150, 5050 ], [ 5050, 0, 300, -300, 4750 ], [ 4750, 0, 0, 0, 4750 ] ], months.map { |r| r.cells.drop(1).map(&:to_i) }
    months.each_cons(2) { |a, b| assert_equal a.cells.last, b.cells[1] }
    assert_equal [ "Total", nil, 400, 550, -150, nil ], table.rows.last.cells.map { |c| c.is_a?(BigDecimal) ? c.to_i : c }
  end

  # ── Trial balance ──

  test "the trial balance with no start date is every balance as at the date" do
    report = Reports::TrialBalance.new(organization: @org, options: options({ to: "2026-03-31" }, preset: nil))
    table  = report.to_table

    assert_equal "As at Mar 31, 2026", table.subtitle
    assert_equal [ "Code", "Account", "Type", "Debit", "Credit" ], table.columns.map(&:label)
    assert_includes table.rows.map(&:cells), [ "100", "Bank", "Asset", BigDecimal("4750"), nil ]
    assert_includes table.rows.map(&:cells), [ "200", "Sales", "Revenue", nil, BigDecimal("1600") ]
    assert report.balanced?
  end

  test "over a range it shows opening, the period's debits and credits, and closing, which is the trial balance at the end date" do
    ranged = Reports::TrialBalance.new(organization: @org, options: options({ from: "2026-01-01", to: "2026-03-31" }, preset: nil))
    table  = ranged.to_table

    assert_equal "Jan 1 – Mar 31, 2026", table.subtitle
    assert_equal [ "Code", "Account", "Type", "Opening", "Debit", "Credit", "Closing debit", "Closing credit" ], table.columns.map(&:label)
    assert_equal [ "100", "Bank", "Asset", BigDecimal("4900"), BigDecimal("400"), BigDecimal("550"), BigDecimal("4750"), nil ], table.rows.find { |r| r.cells[1] == "Bank" }.cells
    assert_equal [ BigDecimal("-600"), nil, BigDecimal("1000"), nil, BigDecimal("1600") ], table.rows.find { |r| r.cells[1] == "Sales" }.cells.drop(3), "a credit balance opens negative"

    as_at = Reports::TrialBalance.new(organization: @org, options: options({ to: "2026-03-31" }, preset: nil))
    assert_equal as_at.rows.map { |r| [ r.account, r.debit, r.credit ] }, ranged.rows.map { |r| [ r.account, r.debit, r.credit ] }
    assert_equal [ as_at.total_debit, as_at.total_credit ], table.rows.last.cells.last(2)
    assert_equal 0, table.rows.last.cells[3], "openings net to nothing"
    assert ranged.balanced?
  end

  # ── Owner's equity ──

  test "the equity summary shows each equity account and the earnings, opening, movement and closing" do
    table = Reports::EquitySummary.new(organization: @org, options: options(from: "2026-01-01", to: "2026-03-31")).to_table

    assert_equal "Owner's equity summary", table.title
    assert_equal [ "Code", "Account", "Opening", "Movement", "Closing" ], table.columns.map(&:label)
    assert_equal [ 5000, 0, 5000 ],   figures(table, "Owner capital")
    assert_equal [ 0, -300, -300 ],   figures(table, "Owner drawings")
    assert_equal [ 500, 0, 500 ],     figures(table, "Retained earnings"), "last year's 600 less 100"
    assert_equal [ 0, 670, 670 ],     figures(table, "Current year earnings")
    assert_equal [ 5500, 370, 5870 ], figures(table, "Total equity")

    sheet = Reports::BalanceSheet.new(organization: @org, as_of: Date.new(2026, 3, 31))
    assert_equal sheet.total_equity + sheet.net_income, BigDecimal("5870")
  end

  test "a range that starts mid-year opens with the year's earnings so far" do
    table = Reports::EquitySummary.new(organization: @org, options: options(from: "2026-03-01", to: "2026-03-31")).to_table
    assert_equal [ 750, -80, 670 ], figures(table, "Current year earnings")
    assert_equal [ 500, 0, 500 ],   figures(table, "Retained earnings")
  end

  private

  def options(params, defaults = {}) = Reports::Options.from_params(params, today: TODAY, defaults: defaults)
  def gl_summary(params) = Reports::GeneralLedgerSummary.new(organization: @org, options: options(params))
  def figures(table, label) = table.rows.find { |r| r.cells[1] == label }.cells.drop(2).map(&:to_i)

  def journal(date, debit, credit, amount)
    @org.documents.create!(date: date, documentable: JournalEntry.new(narrative: "Adj",
      lines_attributes: [ { account_id: debit.id, debit_amount: amount, credit_amount: 0 }, { account_id: credit.id, debit_amount: 0, credit_amount: amount } ]))
  end
end
