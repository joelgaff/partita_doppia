require "test_helper"

class Reports::CashBasisBalanceSheetTest < ActiveSupport::TestCase
  setup do
    @org = organizations(:one)
    Current.organization = @org
    @bank    = create_bank_account(@org, name: "Bank", code: "100")
    @ar      = Plutus::Asset.create!(tenant: @org, name: "Receivables", code: "120")
    @ap      = Plutus::Liability.create!(tenant: @org, name: "Payables", code: "300")
    @tax     = Plutus::Liability.create!(tenant: @org, name: "Sales tax", code: "310")
    @owner   = Plutus::Equity.create!(tenant: @org, name: "Owner capital", code: "900")
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "200")
    @hosting = Plutus::Expense.create!(tenant: @org, name: "Hosting", code: "400")
    @org.settings.update!(receivable_account: @ar, payable_account: @ap)
    rate = @org.tax_rates.create!(name: "Sales tax 10%", rate: "0.10", liability_account: @tax)

    journal Date.new(2025, 6, 1), [ [ @bank.account, 5000, 0 ], [ @owner, 0, 5000 ] ]
    # Last year: an invoice paid half then, half this year; a bill still unpaid.
    old = create_invoice(@org, client_name: "Acme", amount: 1000, receivable: @ar, revenue: @sales, date: Date.new(2025, 11, 1), tax_rate: rate)
    pay old, 550, Date.new(2025, 12, 10)
    pay old, 550, Date.new(2026, 2, 10)
    create_bill(@org, vendor: "Hostco", amount: 300, category: @hosting, payable: @ap, date: Date.new(2025, 12, 20))
    # This year: an invoice not paid at all, a bill paid in part, an expense, an accrual that moves no money.
    create_invoice(@org, client_name: "Birch", amount: 700, receivable: @ar, revenue: @sales, date: Date.new(2026, 3, 1), tax_rate: rate)
    bill = create_bill(@org, vendor: "Hostco", amount: 200, category: @hosting, payable: @ap, date: Date.new(2026, 3, 5))
    pay bill, 50, Date.new(2026, 3, 20)
    create_expense(@org, vendor: "Hostco", amount: 80, category: @hosting, bank_account: @bank, date: Date.new(2026, 3, 9))
    journal Date.new(2026, 3, 31), [ [ @hosting, 40, 0 ], [ @ap, 0, 40 ] ], cash_basis: false
  end

  test "on cash basis receivables and payables read zero and the sheet still balances" do
    table = sheet(as_of: "2026-03-31", basis: "cash", zero_rows: "1").to_table

    assert_equal 0, amount(table, "Receivables")
    assert_equal 0, amount(table, "Payables")
    assert_equal 5970, amount(table, "Bank")              # 5000 + 550 + 550 - 50 - 80
    assert_equal 100,  amount(table, "Sales tax")         # the tax in what was paid, not what was invoiced
    assert_equal 5970, amount(table, "Total assets")
    assert_equal 5970, amount(table, "Total liabilities and equity")
    assert sheet(as_of: "2026-03-31", basis: "cash").balanced?
    assert_equal "As of Mar 31, 2026 · Cash basis", table.subtitle
  end

  test "earnings are what the cash basis profit and loss says, year by year" do
    table = sheet(as_of: "2026-03-31", basis: "cash").to_table
    assert_equal 500, amount(table, "Retained earnings")        # 2025: the half of the invoice that was paid
    assert_equal 370, amount(table, "Current year earnings")    # 500 in, 50 + 80 out

    year = Reports::Options.from_params({ from: "2026-01-01", to: "2026-03-31", basis: "cash" })
    assert_equal BigDecimal("370"), Reports::ProfitAndLoss.new(organization: @org, options: year).net_income
  end

  test "the accrual sheet is untouched" do
    table = sheet(as_of: "2026-03-31").to_table
    assert_equal 770, amount(table, "Receivables")
    assert_equal 490, amount(table, "Payables")                 # 300 + 150 + the 40 accrued
    assert_equal 170, amount(table, "Sales tax")
    assert_equal "As of Mar 31, 2026 · Accrual basis", table.subtitle
  end

  test "each compared date balances on cash basis" do
    r = sheet(as_of: "2026-03-31", basis: "cash", compare_count: "2", compare_unit: "quarter")
    assert r.balanced?
    assert_equal [ 5970, 5550, 5000 ], r.to_table.rows.find { |row| row.cells.include?("Total assets") }.cells.drop(2).map(&:to_i)
  end

  test "anything else sitting on a control account comes off earnings, so the sheet balances" do
    journal Date.new(2026, 1, 5), [ [ @ar, 250, 0 ], [ @sales, 0, 250 ] ]   # a receivable put there by hand

    r = sheet(as_of: "2026-03-31", basis: "cash", zero_rows: "1")
    assert_equal 0, amount(r.to_table, "Receivables")
    assert_equal 370, amount(r.to_table, "Current year earnings"), "the 250 was never received"
    assert r.balanced?
  end

  test "the year-by-year note under retained earnings is left off: it is read from the accrual ledger" do
    assert_empty sheet(as_of: "2026-03-31", basis: "cash").to_table.rows.select { |r| r.kind == :note }
    assert_not_empty sheet(as_of: "2026-03-31").to_table.rows.select { |r| r.kind == :note }
  end

  test "it takes the same number of queries however many invoices have been paid" do
    count = -> {
      queries = 0
      counter = ->(*, payload) { queries += 1 unless payload[:name].in?(%w[SCHEMA TRANSACTION]) }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { sheet(as_of: "2026-03-31", basis: "cash").to_table }
      queries
    }
    before = count.call
    5.times do |i|
      invoice = create_invoice(@org, client_name: "Acme", amount: 100 + i, receivable: @ar, revenue: @sales, date: Date.new(2026, 2, 1 + i))
      pay invoice, 100 + i, Date.new(2026, 2, 10 + i)
    end
    assert_equal before, count.call
  end

  private

  def sheet(params) = Reports::BalanceSheet.new(organization: @org, options: Reports::Options.from_params(params, defaults: { preset: nil }))
  def amount(table, label) = table.rows.find { |r| r.cells.include?(label) }.cells.last.to_i
  def pay(document, amount, date) = document.payments.create!(organization: @org, amount: amount, paid_on: date, bank_account: @bank)

  def journal(date, lines, **attrs)
    @org.documents.create!(date: date, documentable: JournalEntry.new(narrative: "Adj", **attrs,
      lines_attributes: lines.map { |account, debit, credit| { account_id: account.id, debit_amount: debit, credit_amount: credit } }))
  end
end
