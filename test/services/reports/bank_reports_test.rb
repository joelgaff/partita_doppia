require "test_helper"

class Reports::BankReportsTest < ActiveSupport::TestCase
  TODAY = Date.new(2026, 4, 20)

  setup do
    @org = organizations(:one)
    Current.organization = @org
    @bank    = create_bank_account(@org, name: "Checking", code: "100")
    @savings = create_bank_account(@org, name: "Savings", code: "101", kind: "savings")
    @card    = create_bank_account(@org, name: "Rewards Card", code: "210", kind: "credit_card")
    @ar      = Plutus::Asset.create!(tenant: @org, name: "AR", code: "120")
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "200")
    @hosting = Plutus::Expense.create!(tenant: @org, name: "Hosting", code: "400")
    @equity  = Plutus::Equity.create!(tenant: @org, name: "Capital", code: "900")

    journal Date.new(2026, 1, 2), @bank.account, @equity, 5000            # opening money, before any statement
    @invoice = create_invoice(@org, client_name: "Acme", amount: 1000, receivable: @ar, revenue: @sales, date: Date.new(2026, 3, 1))
    @paid    = @invoice.payments.create!(organization: @org, amount: 600, paid_on: Date.new(2026, 3, 10), bank_account: @bank)
    @pending = @invoice.payments.create!(organization: @org, amount: 400, paid_on: Date.new(2026, 3, 30), bank_account: @bank)
    @rent    = create_expense(@org, vendor: "Hostco", amount: 250, category: @hosting, bank_account: @bank, date: Date.new(2026, 3, 12))
    @cheque  = create_expense(@org, vendor: "Hostco", amount: 75, category: @hosting, bank_account: @bank, date: Date.new(2026, 3, 28))
    @move    = @org.documents.create!(date: Date.new(2026, 3, 15), total: 500, documentable: Transfer.new(from_bank_account: @bank, to_bank_account: @savings))
    create_expense(@org, vendor: "Hostco", amount: 40, category: @hosting, bank_account: @card, date: Date.new(2026, 3, 16))

    @line_in   = line(@bank, Date.new(2026, 3, 10), 600, "ACME PAYMENT")
    @line_rent = line(@bank, Date.new(2026, 3, 12), -250, "HOSTCO 0312")
    @line_move = line(@bank, Date.new(2026, 3, 15), -500, "TRANSFER TO SAVINGS")
    @line_fee  = line(@bank, Date.new(2026, 3, 20), -12, "MONTHLY SERVICE FEE")      # on the statement, not in the books
    @paid.update!(bank_transaction: @line_in);  @line_in.refresh_status!
    @line_rent.update!(document: @rent);        @line_rent.refresh_status!
    @line_move.update!(document: @move);        @line_move.refresh_status!
  end

  # ── Bank summary ──

  test "the bank summary gives each account opening, received, spent and closing, and they add up" do
    table = summary(from: "2026-03-01", to: "2026-03-31").to_table

    assert_equal "Bank summary", table.title
    assert_equal [ "Code", "Account", "Opening", "Received", "Spent", "Closing" ], table.columns.map(&:label)
    assert_equal [ 5000, 1000, 825, 5175 ], figures(table, "Checking")
    assert_equal [ 0, 500, 0, 500 ],        figures(table, "Savings"), "a transfer is spent in one account and received in the other"
    assert_equal [ 0, 0, 40, -40 ],         figures(table, "Rewards Card"), "a card reads as its statement does: owing is negative"
    assert_equal [ 5000, 1500, 865, 5635 ], figures(table, "Total")
    table.rows.each { |r| o, i, out, c = r.cells.last(4); assert_equal c, o + i - out }
    assert_equal @bank.account, table.rows.first.account
  end

  test "an archived bank account shows only while it has a balance or activity" do
    @savings.archive!
    idle = create_bank_account(@org, name: "Old account")
    idle.archive!
    names = summary(from: "2026-03-01", to: "2026-03-31").to_table.rows.map { |r| r.cells[1] }
    assert_includes names, "Savings"
    assert_not_includes names, "Old account"
  end

  # ── Bank reconciliation ──

  test "the reconciliation sets the books beside the statement: outstanding payments and receipts, and lines not yet in the books" do
    r = reconciliation({ as_of: "2026-03-31" })

    assert_equal BigDecimal("5175"), r.book_balance
    assert_equal [ [ @cheque, 75 ] ],  r.outstanding_payments.map { |i| [ i.record, i.amount.to_i ] }
    assert_equal [ [ @pending, 400 ] ], r.outstanding_receipts.map { |i| [ i.record, i.amount.to_i ] }
    assert_equal [ [ @line_fee, -12 ] ], r.unreconciled.map { |i| [ i.record, i.amount.to_i ] }
    assert_equal BigDecimal("4838"), r.expected_statement_balance      # 5,175 + 75 - 400 - 12
    assert_equal [ @line_in, @line_rent, @line_move ], r.reconciled.map(&:record)
  end

  test "money in the books from before the first statement line is taken as cleared" do
    assert_not_includes reconciliation({ as_of: "2026-03-31" }).outstanding_receipts.map { |i| i.amount.to_i }, 5000
  end

  test "with no balance from the bank it is worked out from the lines; a balance given overrides it" do
    worked = reconciliation({ as_of: "2026-03-31" })
    assert_equal BigDecimal("-162"), worked.statement_balance, "600 - 250 - 500 - 12: only what has been imported"
    assert_equal :lines, worked.statement_source

    given = reconciliation({ as_of: "2026-03-31" }, statement_balance: "4838.00")
    assert_equal [ BigDecimal("4838"), :given ], [ given.statement_balance, given.statement_source ]
    assert_equal BigDecimal("0"), given.difference
    assert given.reconciled?
  end

  test "the bank's own balance is used when the feed has one, rolled back to the date" do
    @bank.update!(statement_balance: 4900, statement_balance_at: Time.zone.local(2026, 4, 5, 12))
    line(@bank, Date.new(2026, 4, 2), 62, "INTEREST")

    r = reconciliation({ as_of: "2026-03-31" })
    assert_equal [ BigDecimal("4838"), :feed ], [ r.statement_balance, r.statement_source ]
    assert r.reconciled?
    assert_equal BigDecimal("4900"), reconciliation({ as_of: "2026-04-10" }).statement_balance
  end

  test "a ledger amount the books are missing shows as a difference" do
    r = reconciliation({ as_of: "2026-03-31" }, statement_balance: "4800")
    assert_equal BigDecimal("-38"), r.difference
    assert_not r.reconciled?
  end

  test "as at an earlier date only what had happened by then counts" do
    r = reconciliation({ as_of: "2026-03-14" })
    assert_equal BigDecimal("5350"), r.book_balance
    assert_empty r.outstanding_payments + r.outstanding_receipts + r.unreconciled
    assert_equal BigDecimal("350"), r.statement_balance
  end

  test "a card reconciles in its statement's sign" do
    charge = line(@card, Date.new(2026, 3, 16), -40, "HOSTCO")
    charge.update!(document: Document.joins("INNER JOIN expenses ON expenses.id = documents.documentable_id").where(documentable_type: "Expense", expenses: { bank_account_id: @card.id }).sole)
    charge.refresh_status!

    r = Reports::BankReconciliation.new(organization: @org, bank_account: @card, options: options({ as_of: "2026-03-31" }, preset: nil))
    assert_equal [ BigDecimal("-40"), BigDecimal("-40") ], [ r.book_balance, r.statement_balance ]
    assert r.reconciled?
  end

  test "the summary table is the equation; the detail lists every line under it" do
    table = reconciliation({ as_of: "2026-03-31" }, statement_balance: "4800").to_table
    assert_equal "Bank reconciliation", table.title
    assert_equal "100 Checking · As at Mar 31, 2026", table.subtitle
    assert_equal [ [ "Balance in the books", 5175 ], [ "Plus outstanding payments", 75 ], [ "Less outstanding receipts", 400 ],
                   [ "Plus statement lines not yet reconciled", -12 ], [ "Statement balance expected", 4838 ],
                   [ "Statement balance (entered)", 4800 ], [ "Difference", -38 ] ], table.rows.map { |r| [ r.cells[1], r.cells.last.to_i ] }
    assert_equal :total, table.rows.last.kind

    detail = reconciliation({ as_of: "2026-03-31" }, detail: true).to_table
    assert_equal [ "Outstanding payments", "Outstanding receipts", "Statement lines not yet reconciled", "Reconciled statement lines, Mar 2026", "Summary" ], detail.sections
    assert_equal [ Date.new(2026, 3, 28), "Expense · Hostco", nil, BigDecimal("75") ], detail.rows.find { |r| r.record == @cheque }.cells
    assert_equal [ Date.new(2026, 3, 20), "MONTHLY SERVICE FEE", nil, BigDecimal("-12") ], detail.rows.find { |r| r.record == @line_fee }.cells
  end

  # ── Duplicate statement lines ──

  test "two lines the same day, amount and payee in one account are listed together" do
    a = line(@bank, Date.new(2026, 3, 22), -30, "AMZN Mktp US*2K3")
    b = line(@bank, Date.new(2026, 3, 22), -30, "AMZN Mktp US*9Z1")
    line(@bank, Date.new(2026, 3, 23), -30, "AMZN Mktp US*7Q2")       # another day
    line(@savings, Date.new(2026, 3, 22), -30, "AMZN Mktp US*5T5")    # another account

    report = duplicates(from: "2026-03-01", to: "2026-03-31")
    assert_equal [ [ a, b ] ], report.groups.map { |g| g.lines.sort_by(&:id) }
    table = report.to_table
    assert_equal "Duplicate statement lines", table.title
    assert_equal %i[section row row], table.rows.map(&:kind)
    assert_match(/Checking · Mar 22, 2026 · amzn mktp us/, table.rows.first.cells.compact.first)
  end

  test "two lines the bank numbered apart that are both matched are real repeats, not duplicates" do
    one = line(@bank, Date.new(2026, 3, 25), -20, "COFFEE CART", external_id: "t-1")
    two = line(@bank, Date.new(2026, 3, 25), -20, "COFFEE CART", external_id: "t-2")
    [ one, two ].each do |txn|
      txn.update!(document: create_expense(@org, vendor: "Coffee cart", amount: 20, category: @hosting, bank_account: @bank, date: Date.new(2026, 3, 25)))
      txn.refresh_status!
    end
    assert_empty duplicates(from: "2026-03-01", to: "2026-03-31").groups

    two.update!(document: nil, status: "unmatched")
    assert_equal 1, duplicates(from: "2026-03-01", to: "2026-03-31").groups.size, "one still waiting: worth a look"
  end

  test "ignored lines are out of it, and nothing found says so" do
    line(@bank, Date.new(2026, 3, 22), -30, "AMZN Mktp US*2K3")
    line(@bank, Date.new(2026, 3, 22), -30, "AMZN Mktp US*9Z1").update!(status: "ignored")
    table = duplicates(from: "2026-03-01", to: "2026-03-31").to_table
    assert_equal [ :note ], table.rows.map(&:kind)
  end

  private

  def options(params, defaults = {}) = Reports::Options.from_params(params, today: TODAY, defaults: defaults)
  def summary(**params)    = Reports::BankSummary.new(organization: @org, options: options(params))
  def duplicates(**params) = Reports::DuplicateStatementLines.new(organization: @org, options: options(params))
  def reconciliation(params, statement_balance: nil, detail: false)
    Reports::BankReconciliation.new(organization: @org, bank_account: @bank, options: options(params, preset: nil), statement_balance: statement_balance, detail: detail)
  end
  def figures(table, label) = table.rows.find { |r| r.cells[1] == label }.cells.drop(2).map(&:to_i)

  def line(bank, date, amount, text, **more) = @org.bank_transactions.create!(bank_account: bank, posted_on: date, amount: amount, description: text, **more)

  def journal(date, debit, credit, amount)
    @org.documents.create!(date: date, documentable: JournalEntry.new(narrative: "Opening",
      lines_attributes: [ { account_id: debit.id, debit_amount: amount, credit_amount: 0 }, { account_id: credit.id, debit_amount: 0, credit_amount: amount } ]))
  end
end
