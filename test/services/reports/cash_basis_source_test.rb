require "test_helper"

class Reports::CashBasisSourceTest < ActiveSupport::TestCase
  setup do
    @org = organizations(:one)
    Current.organization = @org
    @klass = @org.tracking_categories.create!(name: "Class", options_attributes: [ { name: "North" }, { name: "South" } ])
    @north, @south = @klass.options.order(:name).to_a
    @bank    = create_bank_account(@org, name: "Bank")
    @ar      = Plutus::Asset.create!(tenant: @org, name: "AR")
    @ap      = Plutus::Liability.create!(tenant: @org, name: "AP")
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Sales")
    @other   = Plutus::Revenue.create!(tenant: @org, name: "Other income")
    @hosting = Plutus::Expense.create!(tenant: @org, name: "Hosting")
    @acme    = @org.contacts.create!(name: "Acme", kind: "customer")
    @host    = @org.contacts.create!(name: "Hostco", kind: "vendor")
    @tax_owed = Plutus::Liability.create!(tenant: @org, name: "Sales tax")
    @taxed    = @org.tax_rates.create!(name: "Sales tax 10%", rate: "0.10", liability_account: @tax_owed)
  end

  test "an invoice paid in two parts is income in the months the money came, not the month it was dated" do
    inv = create_invoice(@org, contact: @acme, amount: 1000, receivable: @ar, revenue: @sales, date: Date.new(2026, 1, 15))
    pay(inv, 400, Date.new(2026, 2, 10))
    pay(inv, 600, Date.new(2026, 3, 5))

    assert_equal BigDecimal("0"),   cash(month(1))[@sales.id]
    assert_equal BigDecimal("400"), cash(month(2))[@sales.id]
    assert_equal BigDecimal("600"), cash(month(3))[@sales.id]
    assert_equal BigDecimal("1000"), accrual(month(1))[@sales.id]
  end

  test "a half-paid invoice shows half of each line, on the line's own account and tracking" do
    inv = invoice(Date.new(2026, 1, 15), [ [ @sales, 800, [ @north ] ], [ @other, 200, [ @south ] ] ])
    pay(inv, 500, Date.new(2026, 2, 10))

    lines = source(month(2)).to_a
    assert_equal [ [ @sales, BigDecimal("400"), [ @north.id ] ], [ @other, BigDecimal("100"), [ @south.id ] ] ],
                 lines.map { |l| [ l.account, l.amount, l.tracking_option_ids ] }
    assert_equal [ Date.new(2026, 2, 10) ], lines.map(&:date).uniq
    assert_equal [ @acme.id ], lines.map(&:contact_id).uniq
    assert_equal BigDecimal("400"), source(month(2), tracking_option_ids: [ @north.id ]).balances[@sales.id]
    assert_equal BigDecimal("0"),   source(month(2), tracking_option_ids: [ @north.id ]).balances[@other.id]
  end

  test "shares are rounded to the cent and the last line takes what is left, so they add up to the payment" do
    inv = invoice(Date.new(2026, 1, 15), [ [ @sales, "33.33", [] ], [ @other, "33.33", [] ], [ @hosting, "33.34", [] ] ])
    pay(inv, 50, Date.new(2026, 2, 10))

    amounts = source(month(2)).map(&:amount)
    assert_equal [ BigDecimal("16.67"), BigDecimal("16.67"), BigDecimal("-16.66") ], amounts   # the third line credits an expense account
    assert_equal BigDecimal("50"), amounts.sum(&:abs)
  end

  test "once an invoice is paid in full, however many payments it took, each line has had exactly its amount" do
    inv = invoice(Date.new(2026, 1, 15), [ [ @sales, "33.33", [] ], [ @other, "33.33", [] ], [ @sales, "33.34", [] ] ])
    [ 10, 20, 30, 40 ].each_with_index { |amount, i| pay(inv, amount, Date.new(2026, 2, 1 + i)) }

    year = cash(Reports::Period.new(from: Date.new(2026, 1, 1), to: Date.new(2026, 12, 31)))
    assert_equal BigDecimal("66.67"), year[@sales.id]
    assert_equal BigDecimal("33.33"), year[@other.id]
    (1..4).each { |day| assert_equal [ 10, 20, 30, 40 ][day - 1], source(Reports::Period.new(from: Date.new(2026, 2, day), to: Date.new(2026, 2, day))).sum(&:amount) }
  end

  test "tax on an invoice is recognised with the payment too, on the tax account" do
    inv = create_invoice(@org, contact: @acme, amount: 1000, receivable: @ar, revenue: @sales, date: Date.new(2026, 1, 15), tax_rate: @taxed)
    pay(inv, 550, Date.new(2026, 2, 10))

    balances = cash(month(2))
    assert_equal BigDecimal("500"), balances[@sales.id]
    assert_equal BigDecimal("50"),  balances[@tax_owed.id]
  end

  test "a bill paid in full is an expense on the day it was paid, for what it accrued" do
    bill = create_bill(@org, contact: @host, vendor: "Hostco", amount: 240, category: @hosting, payable: @ap, date: Date.new(2026, 1, 20))
    pay(bill, 240, Date.new(2026, 3, 2))

    assert_equal BigDecimal("0"),   cash(month(1))[@hosting.id]
    assert_equal BigDecimal("240"), cash(month(3))[@hosting.id]
    assert_equal accrual(month(1))[@hosting.id], cash(month(3))[@hosting.id]
  end

  test "an expense and a deposit are cash already: the same on both bases" do
    create_expense(@org, contact: @host, vendor: "Hostco", amount: 75, category: @hosting, bank_account: @bank, date: Date.new(2026, 2, 3))
    @org.documents.create!(date: Date.new(2026, 2, 4), contact: @acme, documentable: Deposit.new(bank_account: @bank),
      line_items_attributes: [ { description: "sponsor", quantity: 1, unit_amount: 90, account_id: @other.id } ])

    assert_equal accrual(month(2)).to_h, cash(month(2)).to_h
    assert_equal BigDecimal("75"), cash(month(2))[@hosting.id]
    assert_equal BigDecimal("90"), cash(month(2))[@other.id]
  end

  test "drafts, voided documents and removed payments count for nothing" do
    create_invoice(@org, contact: @acme, amount: 700, receivable: @ar, revenue: @sales, date: Date.new(2026, 2, 1), state: "draft")
    voided = create_invoice(@org, contact: @acme, amount: 900, receivable: @ar, revenue: @sales, date: Date.new(2026, 2, 1))
    pay(voided, 900, Date.new(2026, 2, 5))
    voided.void!
    kept = create_invoice(@org, contact: @acme, amount: 300, receivable: @ar, revenue: @sales, date: Date.new(2026, 2, 1))
    pay(kept, 100, Date.new(2026, 2, 6)).unwind!

    assert_empty source(month(2)).to_a
  end

  test "a journal counts on cash basis unless it is marked not to" do
    journal(Date.new(2026, 2, 8), [ [ @hosting, 40, 0 ], [ @bank.account, 0, 40 ] ])
    journal(Date.new(2026, 2, 9), [ [ @hosting, 500, 0 ], [ @ap, 0, 500 ] ], cash_basis: false)

    assert_equal BigDecimal("40"),  cash(month(2))[@hosting.id]
    assert_equal BigDecimal("540"), accrual(month(2))[@hosting.id]
  end

  test "a journal shows on cash basis reports unless told otherwise" do
    assert JournalEntry.new.cash_basis
  end

  test "a contact filter keeps that contact's payments" do
    inv = create_invoice(@org, contact: @acme, amount: 300, receivable: @ar, revenue: @sales, date: Date.new(2026, 1, 15))
    pay(inv, 300, Date.new(2026, 2, 10))

    assert_equal BigDecimal("300"), source(month(2), contact_id: @acme.id).balances[@sales.id]
    assert_empty source(month(2), contact_id: @host.id).to_a
  end

  private

  def month(n) = Reports::Period.new(from: Date.new(2026, n, 1), to: Date.new(2026, n, -1))
  def source(period, **filters) = Reports::CashBasisSource.new(organization: @org, period: period, **filters)
  def cash(period)    = source(period).balances
  def accrual(period) = Reports::LineSource.new(organization: @org, period: period).balances

  def pay(document, amount, date) = document.payments.create!(organization: @org, amount: amount, paid_on: date, bank_account: @bank)

  def journal(date, lines, **attrs)
    @org.documents.create!(date: date, documentable: JournalEntry.new(narrative: "Adj", **attrs,
      lines_attributes: lines.map { |account, debit, credit| { account_id: account.id, debit_amount: debit, credit_amount: credit } }))
  end

  def invoice(date, lines)
    @org.documents.create!(date: date, contact: @acme,
      documentable: Invoice.new(due_date: date + 30, receivable_account: @ar),
      line_items_attributes: lines.map { |account, amount, options|
        { description: "x", quantity: 1, unit_amount: amount, account_id: account.id, tracking_option_ids: options.map(&:id) } })
  end
end
