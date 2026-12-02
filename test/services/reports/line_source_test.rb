require "test_helper"

class Reports::LineSourceTest < ActiveSupport::TestCase
  class Ledger < Reports::BaseReport
    public :balances
  end

  setup do
    @org = organizations(:one)
    Current.organization = @org
    @klass   = @org.tracking_categories.create!(name: "Class", options_attributes: [ { name: "North" }, { name: "South" } ])
    @year    = @org.tracking_categories.create!(name: "Season", options_attributes: [ { name: "2025" }, { name: "2026" } ])
    @north, @south = @klass.options.order(:name).to_a
    @y2025, @y2026 = @year.options.order(:name).to_a
    @bank    = create_bank_account(@org, name: "Bank")
    @ar      = Plutus::Asset.create!(tenant: @org, name: "AR")
    @ap      = Plutus::Liability.create!(tenant: @org, name: "AP")
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Sales")
    @other   = Plutus::Revenue.create!(tenant: @org, name: "Other income")
    @hosting = Plutus::Expense.create!(tenant: @org, name: "Hosting")
    @travel  = Plutus::Expense.create!(tenant: @org, name: "Travel")
    @acme    = @org.contacts.create!(name: "Acme", kind: "customer")
    @host    = @org.contacts.create!(name: "Hostco", kind: "vendor")
    sales_tax = Plutus::Liability.create!(tenant: @org, name: "Sales tax")
    @taxed   = @org.tax_rates.create!(name: "Sales tax 8%", rate: "0.08", liability_account: sales_tax)
    @sunk    = @org.tax_rates.create!(name: "Unrecoverable 10%", rate: "0.10")

    @march = Date.new(2026, 3, 10)
    invoice(@march, @acme, [ [ @sales, 1000, [ @north, @y2026 ] ], [ @sales, 500, [ @south, @y2026 ] ], [ @other, 25, [] ] ])
    create_invoice(@org, contact: @acme, amount: 300, receivable: @ar, revenue: @sales, date: @march, tax_rate: @taxed)
    create_expense(@org, contact: @host, vendor: "Hostco", amount: 200, category: @hosting, bank_account: @bank, date: @march, tax_rate: @sunk)
    create_bill(@org, contact: @host, vendor: "Hostco", amount: 80, category: @travel, payable: @ap, date: @march + 1)
    journal(@march + 2, [ [ @hosting, 40, 0, [ @north ] ], [ @bank.account, 0, 40, [] ] ])
    @org.documents.create!(date: @march + 3, contact: @host, documentable: Deposit.new(bank_account: @bank),
      line_items_attributes: [ { description: "refund", quantity: 1, unit_amount: 50, account_id: @hosting.id, tracking_option_ids: [ @north.id ] } ])

    # None of these count: a draft, a voided invoice, and one outside the window.
    create_invoice(@org, contact: @acme, amount: 7000, receivable: @ar, revenue: @sales, date: @march, state: "draft")
    create_invoice(@org, contact: @acme, amount: 9000, receivable: @ar, revenue: @sales, date: @march).void!
    create_invoice(@org, contact: @acme, amount: 111, receivable: @ar, revenue: @sales, date: Date.new(2026, 4, 2))
  end

  test "with no filter, each income and expense account sums to what the ledger says" do
    ledger = Ledger.new(organization: @org).balances(march)
    lines  = source.balances

    assert_equal BigDecimal("1800"), lines[@sales.id]
    assert_equal BigDecimal("25"),   lines[@other.id]
    assert_equal BigDecimal("210"),  lines[@hosting.id]   # 200 + 20 tax that can't be reclaimed + 40 journal - 50 refund
    assert_equal BigDecimal("80"),   lines[@travel.id]
    [ @sales, @other, @hosting, @travel ].each { |a| assert_equal ledger[a.id], lines[a.id], a.name }
  end

  test "drafts, voided documents and other dates stay out; an open-ended period takes everything before" do
    all = Reports::LineSource.new(organization: @org, period: Reports::Period.new(from: nil, to: Date.new(2026, 12, 31))).balances
    assert_equal BigDecimal("1911"), all[@sales.id]
  end

  test "a tracking filter keeps only lines carrying that option" do
    north = source(tracking_option_ids: [ @north.id ]).balances
    assert_equal BigDecimal("1000"), north[@sales.id]
    assert_equal BigDecimal("-10"),  north[@hosting.id]   # the journal's 40 less the refund's 50
    assert_equal BigDecimal("0"),    north[@travel.id]
  end

  test "options of one category widen the filter, options of two narrow it" do
    assert_equal BigDecimal("1500"), source(tracking_option_ids: [ @north.id, @south.id ]).balances[@sales.id]
    assert_equal BigDecimal("1000"), source(tracking_option_ids: [ @north.id, @y2026.id ]).balances[@sales.id]
    assert_equal BigDecimal("0"),    source(tracking_option_ids: [ @north.id, @y2025.id ]).balances[@sales.id]
  end

  test "not assigned keeps the lines with no option of that category" do
    none = source(tracking_option_ids: [ "none:#{@klass.id}" ]).balances
    assert_equal BigDecimal("300"), none[@sales.id]      # the taxed invoice; the tracked 1000 and 500 are out
    assert_equal BigDecimal("25"),  none[@other.id]
    assert_equal BigDecimal("220"), none[@hosting.id]    # the expense; the journal and the refund are North's
  end

  test "each option and not assigned add up to everything" do
    parts = [ @north.id, @south.id, "none:#{@klass.id}" ].map { |f| source(tracking_option_ids: [ f ]).balances }
    whole = source.balances
    [ @sales, @other, @hosting, @travel ].each { |a| assert_equal whole[a.id], parts.sum { |p| p[a.id] }, a.name }
  end

  test "not assigned sits beside options of its category and narrows with another category" do
    assert_equal BigDecimal("1300"), source(tracking_option_ids: [ @north.id, "none:#{@klass.id}" ]).balances[@sales.id]
    assert_equal BigDecimal("0"),    source(tracking_option_ids: [ @y2026.id, "none:#{@klass.id}" ]).balances[@sales.id]
    assert_equal BigDecimal("300"),  source(tracking_option_ids: [ "none:#{@klass.id}", "none:#{@year.id}" ]).balances[@sales.id]
  end

  test "not assigned for a category of another organisation finds nothing" do
    theirs = Organization.create!(name: "Elsewhere").tracking_categories.create!(name: "Region")
    assert_empty source(tracking_option_ids: [ "none:#{theirs.id}" ]).to_a
  end

  test "a filter on an option that no longer exists finds nothing, rather than everything" do
    assert_empty source(tracking_option_ids: [ 0 ]).to_a
  end

  test "a contact filter keeps that contact's documents" do
    acme = source(contact_id: @acme.id).balances
    assert_equal BigDecimal("1800"), acme[@sales.id]
    assert_equal BigDecimal("0"),    acme[@hosting.id]
  end

  test "an account filter keeps those accounts" do
    only = source(account_ids: [ @travel.id ]).balances
    assert_equal({ @travel.id => BigDecimal("80") }, only.to_h)
  end

  test "each line comes with its account, date, signed amount, tracking and contact" do
    line = source.to_a.find { |l| l.amount == BigDecimal("500") }
    assert_equal @sales, line.account
    assert_equal @march, line.date
    assert_equal [ @south.id, @y2026.id ].sort, line.tracking_option_ids.sort
    assert_equal @acme.id, line.contact_id
  end

  test "another organisation's lines stay out" do
    other = Organization.create!(name: "Elsewhere")
    assert_empty Reports::LineSource.new(organization: other, period: march).to_a
  end

  private

  def march = Reports::Period.new(from: Date.new(2026, 3, 1), to: Date.new(2026, 3, 31))
  def source(**filters) = Reports::LineSource.new(organization: @org, period: march, **filters)

  def invoice(date, contact, lines)
    @org.documents.create!(date: date, contact: contact,
      documentable: Invoice.new(due_date: date + 30, receivable_account: @ar),
      line_items_attributes: lines.map { |account, amount, options|
        { description: "x", quantity: 1, unit_amount: amount, account_id: account.id, tracking_option_ids: options.map(&:id) } })
  end

  def journal(date, lines)
    @org.documents.create!(date: date, documentable: JournalEntry.new(narrative: "Adj",
      lines_attributes: lines.map { |account, debit, credit, options|
        { account_id: account.id, debit_amount: debit, credit_amount: credit, tracking_option_ids: options.map(&:id) } }))
  end
end
