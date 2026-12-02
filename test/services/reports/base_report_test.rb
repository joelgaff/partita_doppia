require "test_helper"

class Reports::BaseReportTest < ActiveSupport::TestCase
  # BaseReport's readers are protected; a report subclass is how they're reached.
  class Probe < Reports::BaseReport
    public :balances, :accounts_scope
  end

  setup do
    @org = organizations(:one)
    Current.organization = @org
    @bank     = Plutus::Asset.create!(tenant: @org, name: "Bank")
    @loan     = Plutus::Liability.create!(tenant: @org, name: "Loan")
    @owner    = Plutus::Equity.create!(tenant: @org, name: "Owner capital")
    @sales    = Plutus::Revenue.create!(tenant: @org, name: "Sales")
    @rent     = Plutus::Expense.create!(tenant: @org, name: "Rent")
    @discount = Plutus::Revenue.create!(tenant: @org, name: "Discounts given", contra: true)
    @deprec   = Plutus::Asset.create!(tenant: @org, name: "Accumulated depreciation", contra: true)
    @idle     = Plutus::Expense.create!(tenant: @org, name: "Never used")

    post Date.new(2026, 1, 10), debit: @bank,     credit: @owner,  amount: 1000
    post Date.new(2026, 2, 3),  debit: @bank,     credit: @sales,  amount: 500
    post Date.new(2026, 2, 20), debit: @rent,     credit: @bank,   amount: 200
    post Date.new(2026, 2, 21), debit: @discount, credit: @bank,   amount: 25
    post Date.new(2026, 3, 5),  debit: @bank,     credit: @loan,   amount: 300
    post Date.new(2026, 3, 31), debit: @rent,     credit: @deprec, amount: 40
    post Date.new(2026, 4, 1),  debit: @bank,     credit: @sales,  amount: 999
  end

  test "balances for a period are signed the way each kind of account reads" do
    b = Probe.new(organization: @org).balances(period("2026-02-01", "2026-03-31"))

    assert_equal BigDecimal("575"), b[@bank.id]       # +500 -200 -25 +300
    assert_equal BigDecimal("300"), b[@loan.id]
    assert_equal BigDecimal("500"), b[@sales.id]
    assert_equal BigDecimal("240"), b[@rent.id]
    assert_equal BigDecimal("25"),  b[@discount.id]   # a contra revenue account grows on the debit side
    assert_equal BigDecimal("40"),  b[@deprec.id]     # a contra asset grows on the credit side
  end

  test "an account with nothing in the period reads zero" do
    b = Probe.new(organization: @org).balances(period("2026-02-01", "2026-03-31"))
    assert_equal BigDecimal("0"), b[@owner.id]
    assert_equal BigDecimal("0"), b[@idle.id]
  end

  test "a period with no start takes everything up to its end" do
    b = Probe.new(organization: @org).balances(Reports::Period.new(from: nil, to: Date.new(2026, 2, 28)))
    assert_equal BigDecimal("1275"), b[@bank.id]
    assert_equal BigDecimal("1000"), b[@owner.id]
  end

  test "balances agree with Plutus's own balance for every account" do
    range = Date.new(2026, 2, 1)..Date.new(2026, 3, 31)
    report = Probe.new(organization: @org)
    b = report.balances(Reports::Period.new(from: range.begin, to: range.end))
    report.accounts_scope.each do |a|
      assert_equal a.balance(from_date: range.begin, to_date: range.end), b[a.id], a.name
    end
  end

  test "another organisation's postings stay out" do
    other = Organization.create!(name: "Elsewhere")
    theirs = Plutus::Asset.create!(tenant: other, name: "Their bank")
    their_sales = Plutus::Revenue.create!(tenant: other, name: "Their sales")
    post Date.new(2026, 2, 5), debit: theirs, credit: their_sales, amount: 70

    b = Probe.new(organization: @org).balances(period("2026-02-01", "2026-03-31"))
    assert_equal BigDecimal("0"), b[theirs.id]
  end

  test "one query per column, however many accounts" do
    report = Probe.new(organization: @org)
    assert_queries_count(1) { report.balances(period("2026-02-01", "2026-03-31")) }
  end

  test "a column asked for twice is read once" do
    report = Probe.new(organization: @org)
    report.balances(period("2026-02-01", "2026-03-31"))
    assert_no_queries { report.balances(period("2026-02-01", "2026-03-31")) }
  end

  private

  def period(from, to) = Reports::Period.new(from: Date.parse(from), to: Date.parse(to))

  def post(date, debit:, credit:, amount:)
    Ledger.post(description: "t", commercial_document: nil, date: date,
                debits: [ { account: debit, amount: amount } ],
                credits: [ { account: credit, amount: amount } ])
  end
end
