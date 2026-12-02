require "test_helper"

# The general ledger widened into Xero's Account Transactions: many accounts,
# a block each, with where every posting came from.
class Reports::AccountTransactionsTest < ActiveSupport::TestCase
  setup do
    @org = organizations(:one)
    Current.organization = @org
    @klass = @org.tracking_categories.create!(name: "Class", options_attributes: [ { name: "North" } ])
    @north = @klass.options.first
    @bank    = create_bank_account(@org, name: "Bank", code: "100")
    @savings = create_bank_account(@org, name: "Savings", code: "101", kind: "savings")
    @ar      = Plutus::Asset.create!(tenant: @org, name: "AR", code: "120")
    @ap      = Plutus::Liability.create!(tenant: @org, name: "AP", code: "300")
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "200")
    @hosting = Plutus::Expense.create!(tenant: @org, name: "Hosting", code: "400")
    @idle    = Plutus::Expense.create!(tenant: @org, name: "Never used", code: "499")
    @acme    = @org.contacts.create!(name: "Acme", kind: "customer")
    @host    = @org.contacts.create!(name: "Hostco", kind: "vendor")

    @feb = create_invoice(@org, contact: @acme, amount: 400, receivable: @ar, revenue: @sales, date: Date.new(2026, 2, 10), reference: "PO-7")
    @mar = @org.documents.create!(date: Date.new(2026, 3, 5), contact: @acme, documentable: Invoice.new(due_date: Date.new(2026, 4, 4), receivable_account: @ar),
      line_items_attributes: [ { description: "x", quantity: 1, unit_amount: 1000, account_id: @sales.id, tracking_option_ids: [ @north.id ] } ])
    @payment = @feb.payments.create!(organization: @org, amount: 400, paid_on: Date.new(2026, 3, 9), bank_account: @bank)
    @expense = create_expense(@org, contact: @host, vendor: "Hostco", amount: 300, category: @hosting, bank_account: @bank, date: Date.new(2026, 3, 12))
    @bill    = create_bill(@org, contact: @host, vendor: "Hostco", amount: 80, category: @hosting, payable: @ap, date: Date.new(2026, 3, 14))
    @journal = @org.documents.create!(date: Date.new(2026, 3, 20), documentable: JournalEntry.new(narrative: "Reclass",
      lines_attributes: [ { account_id: @hosting.id, debit_amount: 25, credit_amount: 0 }, { account_id: @sales.id, debit_amount: 0, credit_amount: 25 } ]))
    @transfer = @org.documents.create!(date: Date.new(2026, 3, 21), total: 150, documentable: Transfer.new(from_bank_account: @bank, to_bank_account: @savings))
    @org.documents.create!(date: Date.new(2026, 3, 22), contact: @acme, documentable: Deposit.new(bank_account: @bank),
      line_items_attributes: [ { description: "refund", quantity: 1, unit_amount: 50, account_id: @hosting.id } ])
    create_invoice(@org, contact: @acme, amount: 7000, receivable: @ar, revenue: @sales, date: Date.new(2026, 3, 6), state: "draft")
    create_invoice(@org, contact: @acme, amount: 9000, receivable: @ar, revenue: @sales, date: Date.new(2026, 3, 6)).void!
  end

  test "each account asked for gets a block: opening balance, its postings in order, closing balance" do
    blocks = report(accounts: [ @ar, @sales ]).blocks

    assert_equal [ @ar, @sales ], blocks.map(&:account)
    ar = blocks.first
    assert_equal BigDecimal("400"), ar.opening
    assert_equal [ [ Date.new(2026, 3, 5), 1000, 0, 1400 ], [ Date.new(2026, 3, 9), 0, 400, 1000 ] ],
                 ar.lines.map { |l| [ l.date, l.debit.to_i, l.credit.to_i, l.running_balance.to_i ] }
    assert_equal BigDecimal("1000"), ar.closing
    blocks.each { |b| assert_equal b.closing, b.opening + b.lines.sum { |l| b.account.type.in?(%w[Plutus::Asset Plutus::Expense]) ? l.debit - l.credit : l.credit - l.debit } }
    assert_equal BigDecimal("1025"), blocks.second.closing - blocks.second.opening, "drafts and voided documents are not postings"
  end

  test "a posting says where it came from, who it was with, its reference and the document behind it" do
    by_source = report(accounts: [ @bank.account, @hosting, @sales, @ar ]).blocks.flat_map(&:lines).index_by(&:source)

    assert_equal [ "Bill", "Deposit", "Expense", "Invoice", "Manual journal", "Payment", "Transfer" ], by_source.keys.sort
    assert_equal [ "Acme", @mar ], [ by_source["Invoice"].contact, by_source["Invoice"].document ]
    assert_equal [ "Acme", @payment ], [ by_source["Payment"].contact, by_source["Payment"].document ]
    assert_equal "Hostco", by_source["Expense"].contact
    assert_nil by_source["Manual journal"].contact
    assert_equal "PO-7", report(accounts: [ @sales ], from: "2026-02-01").blocks.first.lines.first.reference
  end

  test "a journal imported from Xero keeps the kind of transaction it was there" do
    @journal.journal_entry.update!(xero_source_type: "CASHPAID")
    assert_includes report(accounts: [ @hosting ]).blocks.first.lines.map(&:source), "Spend money"
  end

  test "with no account named it is every account with a balance or a posting: the general ledger in detail" do
    all = report.blocks.map(&:account)
    assert_equal [ @bank.account, @savings.account, @ar, @sales, @ap, @hosting ].map(&:name).sort, all.map(&:name).sort
    assert_not_includes all, @idle
  end

  test "an account asked for by itself shows even when nothing happened in it" do
    block = report(accounts: [ @idle ]).blocks.sole
    assert_equal [ 0, [], 0 ], [ block.opening.to_i, block.lines, block.closing.to_i ]
  end

  test "a tracking filter reads the lines carrying that option, opening balance included" do
    block = report(accounts: [ @sales ], tracking_option_ids: [ @north.id.to_s ]).blocks.sole
    assert_equal [ [ "Invoice", 1000 ] ], block.lines.map { |l| [ l.source, l.credit.to_i ] }
    assert_equal BigDecimal("1000"), block.closing

    later = report(accounts: [ @sales ], tracking_option_ids: [ @north.id.to_s ], from: "2026-04-01", to: "2026-04-30").blocks.sole
    assert_equal [ 1000, 1000 ], [ later.opening.to_i, later.closing.to_i ]
  end

  test "the table has a section an account when there are several, and one block without a heading for one" do
    table = report(accounts: [ @ar, @sales ]).to_table
    assert_equal "Account transactions", table.title
    assert_equal "Mar 2026", table.subtitle
    assert_equal [ "Date", "Source", "Description", "Reference", "Contact", "Debit", "Credit", "Balance" ], table.columns.map(&:label)
    assert_equal %i[section note row row subtotal section note row row subtotal], table.rows.map(&:kind)
    assert_equal [ "120 AR", "200 Sales" ], table.sections
    assert_equal [ Date.new(2026, 3, 9), "Payment", "Payment received: #{@feb.label} — Acme", "PO-7", "Acme", nil, BigDecimal("400"), BigDecimal("1000") ], table.rows[3].cells
    assert_equal @payment, table.rows[3].record

    one = report(accounts: [ @ar ]).to_table
    assert_equal "120 AR · Mar 2026", one.subtitle
    assert_equal %i[note row row total], one.rows.map(&:kind)
    assert_equal [ "Opening balance", BigDecimal("400") ], one.rows.first.cells.values_at(2, 7)
    assert_equal [ "Closing balance", BigDecimal("1000") ], one.rows.last.cells.values_at(2, 7)
  end

  test "the old single-account interface still answers" do
    r = Reports::GeneralLedger.new(organization: @org, account: @ar)
    assert_equal @ar, r.account
    assert_equal 3, r.lines.size
    assert_equal BigDecimal("0"), r.opening_balance
    assert_equal BigDecimal("1000"), r.closing_balance
  end

  test "it takes a handful of queries however many postings there are" do
    queries = 0
    counter = ->(*, payload) { queries += 1 unless payload[:name].in?(%w[SCHEMA TRANSACTION]) }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { report.to_table }
    assert_operator queries, :<=, 20   # a query a kind of document, not one a posting
    before = queries
    3.times { |i| create_expense(@org, contact: @host, vendor: "Hostco", amount: 10 + i, category: @hosting, bank_account: @bank, date: Date.new(2026, 3, 25)) }
    queries = 0
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { report.to_table }
    assert_equal before, queries
  end

  private

  def report(accounts: nil, **params)
    options = Reports::Options.from_params({ from: "2026-03-01", to: "2026-03-31" }.merge(params), today: Date.new(2026, 4, 20))
    Reports::GeneralLedger.new(organization: @org, accounts: accounts, options: options)
  end
end
