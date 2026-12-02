require "test_helper"

class Reports::JournalAndExceptionsTest < ActiveSupport::TestCase
  TODAY = Date.new(2026, 4, 20)

  setup do
    @org = organizations(:one)
    Current.organization = @org
    @bank    = create_bank_account(@org, name: "Bank", code: "100")
    @ar      = Plutus::Asset.create!(tenant: @org, name: "AR", code: "120")
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "200")
    @hosting = Plutus::Expense.create!(tenant: @org, name: "Hosting", code: "400")
    @travel  = Plutus::Expense.create!(tenant: @org, name: "Travel", code: "410")
    @tax_due = Plutus::Liability.create!(tenant: @org, name: "Sales tax", code: "310")
    @taxed   = @org.tax_rates.create!(name: "Sales tax 10%", rate: "0.10", liability_account: @tax_due)
  end

  # ── Journal report ──

  test "the journal report lists every entry in order with its legs, and each balances" do
    invoice = create_invoice(@org, client_name: "Acme", amount: 500, receivable: @ar, revenue: @sales, date: Date.new(2026, 3, 5), tax_rate: @taxed)
    payment = invoice.payments.create!(organization: @org, amount: 550, paid_on: Date.new(2026, 3, 9), bank_account: @bank)
    create_expense(@org, vendor: "Hostco", amount: 40, category: @hosting, bank_account: @bank, date: Date.new(2026, 3, 2))
    create_expense(@org, vendor: "Hostco", amount: 1, category: @hosting, bank_account: @bank, date: Date.new(2026, 4, 2))   # outside

    report = journal_report({ from: "2026-03-01", to: "2026-03-31" })
    assert_equal [ [ Date.new(2026, 3, 2), "Expense" ], [ Date.new(2026, 3, 5), "Invoice" ], [ Date.new(2026, 3, 9), "Payment" ] ],
                 report.entries.map { |e| [ e.date, e.source ] }
    report.entries.each { |e| assert_equal e.legs.sum(&:debit), e.legs.sum(&:credit) }
    assert_equal [ [ "AR", 550, 0 ], [ "Sales", 0, 500 ], [ "Sales tax", 0, 50 ] ], report.entries.second.legs.map { |l| [ l.account.name, l.debit.to_i, l.credit.to_i ] }
    assert_equal payment, report.entries.last.record

    table = report.to_table
    assert_equal "Journal report", table.title
    assert_equal [ "Date", "Source", "Description", "Account", "Debit", "Credit" ], table.columns.map(&:label)
    assert_equal %i[section row row subtotal], table.rows.first(4).map(&:kind)
    assert_equal [ BigDecimal("1140"), BigDecimal("1140") ], table.rows.last.cells.last(2)
    assert_equal invoice, table.rows.find { |r| r.kind == :section && r.cells[1] == "Invoice" }.record
  end

  test "the journal report can be narrowed to one source" do
    invoice = create_invoice(@org, client_name: "Acme", amount: 500, receivable: @ar, revenue: @sales, date: Date.new(2026, 3, 5))
    invoice.payments.create!(organization: @org, amount: 500, paid_on: Date.new(2026, 3, 9), bank_account: @bank)

    assert_equal %w[Invoice Payment], journal_report({ from: "2026-03-01", to: "2026-03-31" }).sources
    assert_equal %w[Payment], journal_report({ from: "2026-03-01", to: "2026-03-31" }, source: "Payment").entries.map(&:source)
  end

  # ── Ledger exceptions ──

  test "a line far outside what its account usually sees is flagged, with the reason" do
    12.times { |i| create_expense(@org, vendor: "Hostco", amount: 100 + i, category: @hosting, bank_account: @bank, date: Date.new(2025, 5, 10) >> i) }
    odd = create_expense(@org, vendor: "Hostco", amount: 4000, category: @hosting, bank_account: @bank, date: Date.new(2026, 4, 1))
    6.times { |i| create_expense(@org, vendor: "Rail", amount: 50, category: @travel, bank_account: @bank, date: Date.new(2025, 11, 3) >> i) }

    flags = exceptions(to: "2026-04-20").flags
    assert_equal [ odd ], flags.map(&:document)
    assert_equal @hosting, flags.first.account
    assert_match(/\$4,000\.00 is \d+ times this account's usual \$10\d\.\d\d/, flags.first.reason)
  end

  test "a tax rate the account doesn't usually carry is flagged" do
    6.times { |i| create_invoice(@org, client_name: "Acme", amount: 300, receivable: @ar, revenue: @sales, date: Date.new(2025, 11, 3) >> i, tax_rate: @taxed) }
    untaxed = create_invoice(@org, client_name: "Acme", amount: 300, receivable: @ar, revenue: @sales, date: Date.new(2026, 4, 5))

    flags = exceptions(to: "2026-04-20").flags
    assert_equal [ untaxed ], flags.map(&:document)
    assert_equal "No tax, where this account usually carries Sales tax 10%", flags.first.reason
  end

  test "steady accounts, and accounts with too little history to judge, flag nothing" do
    8.times { |i| create_expense(@org, vendor: "Hostco", amount: 100 + i * 5, category: @hosting, bank_account: @bank, date: Date.new(2025, 9, 10) >> i) }
    create_expense(@org, vendor: "Rail", amount: 20, category: @travel, bank_account: @bank, date: Date.new(2026, 3, 1))
    create_expense(@org, vendor: "Rail", amount: 9000, category: @travel, bank_account: @bank, date: Date.new(2026, 4, 1))

    assert_empty exceptions(to: "2026-04-20").flags
    table = exceptions(to: "2026-04-20").to_table
    assert_equal "General ledger exceptions", table.title
    assert_equal [ :note ], table.rows.map(&:kind)
  end

  test "it looks at the twelve months up to the date, and its table links each flag to its document" do
    12.times { |i| create_expense(@org, vendor: "Hostco", amount: 100, category: @hosting, bank_account: @bank, date: Date.new(2025, 5, 10) >> i) }
    old = create_expense(@org, vendor: "Hostco", amount: 5000, category: @hosting, bank_account: @bank, date: Date.new(2025, 4, 1))
    odd = create_expense(@org, vendor: "Hostco", amount: 5000, category: @hosting, bank_account: @bank, date: Date.new(2026, 4, 1))

    table = exceptions(to: "2026-04-20").to_table
    assert_equal "Apr 21, 2025 – Apr 20, 2026", table.subtitle
    assert_equal [ "Date", "Account", "Description", "Amount", "Why" ], table.columns.map(&:label)
    assert_equal [ odd ], table.rows.map(&:record)
    assert_not_includes table.rows.map(&:record), old
  end

  private

  def options(params, defaults = {}) = Reports::Options.from_params(params, today: TODAY, defaults: defaults)
  def journal_report(params, source: nil) = Reports::JournalReport.new(organization: @org, options: options(params), source: source)
  def exceptions(**params) = Reports::LedgerExceptions.new(organization: @org, options: options(params, preset: nil))
end
