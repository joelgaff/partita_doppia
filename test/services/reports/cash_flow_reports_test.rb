require "test_helper"

class Reports::CashFlowReportsTest < ActiveSupport::TestCase
  TODAY = Date.new(2026, 4, 20)

  setup do
    @org = organizations(:one)
    Current.organization = @org
    @bank    = create_bank_account(@org, name: "Checking", code: "100")
    @savings = create_bank_account(@org, name: "Savings", code: "101", kind: "savings")
    @card    = create_bank_account(@org, name: "Rewards Card", code: "210", kind: "credit_card")
    @ar      = Plutus::Asset.create!(tenant: @org, name: "AR", code: "120")
    @van     = Plutus::Asset.create!(tenant: @org, name: "Vehicles", code: "150", xero_type: "FIXED")
    @ap      = Plutus::Liability.create!(tenant: @org, name: "AP", code: "300")
    @tax     = Plutus::Liability.create!(tenant: @org, name: "Sales tax", code: "310")
    @loan    = Plutus::Liability.create!(tenant: @org, name: "Bank loan", code: "350", xero_type: "TERMLIAB")
    @capital = Plutus::Equity.create!(tenant: @org, name: "Owner capital", code: "900")
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "200")
    @hosting = Plutus::Expense.create!(tenant: @org, name: "Hosting", code: "400")
    rate = @org.tax_rates.create!(name: "Sales tax 10%", rate: "0.10", liability_account: @tax)

    journal Date.new(2026, 1, 5), @bank.account, @capital, 5000                          # owner puts money in
    inv = create_invoice(@org, client_name: "Acme", amount: 1000, receivable: @ar, revenue: @sales, date: Date.new(2026, 1, 20), tax_rate: rate)
    inv.payments.create!(organization: @org, amount: 550, paid_on: Date.new(2026, 2, 10), bank_account: @bank)
    inv.payments.create!(organization: @org, amount: 550, paid_on: Date.new(2026, 3, 10), bank_account: @bank)
    bill = create_bill(@org, vendor: "Hostco", amount: 200, category: @hosting, payable: @ap, date: Date.new(2026, 2, 1))
    bill.payments.create!(organization: @org, amount: 200, paid_on: Date.new(2026, 3, 12), bank_account: @bank)
    create_expense(@org, vendor: "Hostco", amount: 60, category: @hosting, bank_account: @bank, date: Date.new(2026, 3, 15))
    create_expense(@org, vendor: "Hostco", amount: 45, category: @hosting, bank_account: @card, date: Date.new(2026, 3, 16))   # on the card: no cash yet
    @org.documents.create!(date: Date.new(2026, 3, 18), total: 300, documentable: Transfer.new(from_bank_account: @bank, to_bank_account: @savings))
    @org.documents.create!(date: Date.new(2026, 3, 20), total: 45, documentable: Transfer.new(from_bank_account: @bank, to_bank_account: @card))   # paying the card
    journal Date.new(2026, 3, 22), @van, @bank.account, 900                               # buys a van
    journal Date.new(2026, 3, 25), @bank.account, @loan, 2000                             # borrows
  end

  test "the cash summary puts each movement of cash on the account it was for" do
    table = cash_summary(from: "2026-03-01", to: "2026-03-31").to_table

    assert_equal "Cash summary", table.title
    assert_equal [ "Income", "Sales", "Total income", "Less expenses", "Hosting", "Total expenses", "Surplus (deficit)",
                   "Plus other cash activity", "Vehicles", "Rewards Card", "Sales tax", "Bank loan", "Total other cash activity",
                   "Net cash flows", "Summary", "Opening balance", "Plus net cash flows", "Cash balance" ], table.rows.map { |r| r.cells[1] }
    assert_equal 500,  amount(table, "Sales"), "the invoice's income arrives with its payment, less the tax in it"
    assert_equal 260,  amount(table, "Hosting"), "the bill paid and the expense; the card's charge is not cash yet"
    assert_equal 240,  amount(table, "Surplus (deficit)")
    assert_equal(-45,  amount(table, "Rewards Card"))
    assert_equal 50,   amount(table, "Sales tax")
    assert_equal(-900, amount(table, "Vehicles"))
    assert_equal 2000, amount(table, "Bank loan")
    assert_equal 1345, amount(table, "Net cash flows")
    assert_not_includes table.rows.map { |r| r.cells[1] }, "Savings", "money moved between bank accounts is not a cash flow"
  end

  test "opening balance plus net cash flows is the closing balance of the bank accounts" do
    report = cash_summary(from: "2026-03-01", to: "2026-03-31")
    table  = report.to_table
    assert_equal [ 5550, 1345, 6895 ], [ "Opening balance", "Plus net cash flows", "Cash balance" ].map { |l| amount(table, l) }
    assert_equal @bank.account.balance + @savings.account.balance, BigDecimal("6895")
    assert report.balanced?
  end

  test "periods compare side by side, each adding up" do
    report = cash_summary(preset: "last_month", compare_count: "2")
    table  = report.to_table
    assert_equal [ "Mar 2026", "Feb 2026", "Jan 2026" ], table.columns.drop(2).map(&:label)
    assert_equal [ 500, 500, 0 ],     amounts(table, "Sales")
    assert_equal [ 1345, 550, 5000 ], amounts(table, "Net cash flows")
    assert_equal [ 6895, 5550, 5000 ], amounts(table, "Cash balance")
    assert report.balanced?
  end

  test "the monthly average for the year so far sits beside the period, with the variance from it" do
    table = cash_summary(preset: "last_month", average: "1").to_table
    assert_equal [ "Mar 2026", "Monthly average (YTD)", "Variance %" ], table.columns.drop(2).map(&:label)
    sales = table.rows.find { |r| r.cells[1] == "Sales" }.cells.drop(2)
    assert_equal [ BigDecimal("500"), BigDecimal("333.33"), BigDecimal("50.0") ], sales
    assert_equal %i[money money percent], table.columns.drop(2).map(&:type)
  end

  test "the cash flow statement sorts the same movements into operating, investing and financing" do
    report = Reports::CashFlowStatement.new(organization: @org, options: options(from: "2026-01-01", to: "2026-03-31"))
    table  = report.to_table

    assert_equal "Cash flow statement", table.title
    assert_equal [ "Operating activities", "Receipts from customers", "Payments to suppliers and employees", "Other operating cash", "Net cash from operating activities",
                   "Investing activities", "Vehicles", "Net cash from investing activities",
                   "Financing activities", "Bank loan", "Owner capital", "Net cash from financing activities",
                   "Net cash flows", "Opening cash", "Closing cash" ], table.rows.map { |r| r.cells[1] }
    assert_equal [ 1000, -260, 55, 795 ], [ "Receipts from customers", "Payments to suppliers and employees", "Other operating cash", "Net cash from operating activities" ].map { |l| amount(table, l) }
    assert_equal(-900, amount(table, "Net cash from investing activities"))
    assert_equal 7000, amount(table, "Net cash from financing activities")
    assert_equal [ 6895, 0, 6895 ], [ "Net cash flows", "Opening cash", "Closing cash" ].map { |l| amount(table, l) }
    assert_equal amount(cash_summary(from: "2026-01-01", to: "2026-03-31").to_table, "Net cash flows"), amount(table, "Net cash flows")
  end

  private

  def options(params) = Reports::Options.from_params(params, today: TODAY)
  def cash_summary(**params) = Reports::CashSummary.new(organization: @org, options: options(params))
  def amount(table, label)  = table.rows.find { |r| r.cells[1] == label }.cells[2].to_i
  def amounts(table, label) = table.rows.find { |r| r.cells[1] == label }.cells.drop(2).map(&:to_i)

  def journal(date, debit, credit, amount)
    @org.documents.create!(date: date, documentable: JournalEntry.new(narrative: "Adj",
      lines_attributes: [ { account_id: debit.id, debit_amount: amount, credit_amount: 0 }, { account_id: credit.id, debit_amount: 0, credit_amount: amount } ]))
  end
end
