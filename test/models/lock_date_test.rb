require "test_helper"

# Nothing dated on or before the lock date can be created, changed, voided or removed.
class LockDateTest < ActiveSupport::TestCase
  LOCK = Date.new(2026, 3, 31)

  setup do
    @org = organizations(:one)
    Current.organization = @org
    @bank    = create_bank_account(@org, name: "Bank")
    @savings = create_bank_account(@org, name: "Savings", kind: "savings")
    @ar      = Plutus::Asset.create!(tenant: @org, name: "AR")
    @ap      = Plutus::Liability.create!(tenant: @org, name: "AP")
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Sales")
    @other   = Plutus::Revenue.create!(tenant: @org, name: "Other income")
    @hosting = Plutus::Expense.create!(tenant: @org, name: "Hosting")
    @org.settings.update!(receivable_account: @ar, payable_account: @ap)

    @old     = create_invoice(@org, client_name: "Acme", amount: 500, receivable: @ar, revenue: @sales, date: Date.new(2026, 3, 10))
    @paid    = @old.payments.create!(organization: @org, amount: 100, paid_on: Date.new(2026, 3, 20), bank_account: @bank)
    @draft   = create_invoice(@org, client_name: "Acme", amount: 70, receivable: @ar, revenue: @sales, date: Date.new(2026, 3, 12), state: "draft")
    @journal = @org.documents.create!(date: Date.new(2026, 3, 15), documentable: JournalEntry.new(narrative: "Adj",
      lines_attributes: [ { account_id: @hosting.id, debit_amount: 10, credit_amount: 0 }, { account_id: @bank.account.id, debit_amount: 0, credit_amount: 10 } ]))
    @move    = @org.documents.create!(date: Date.new(2026, 3, 16), total: 50, documentable: Transfer.new(from_bank_account: @bank, to_bank_account: @savings))
    @new     = create_invoice(@org, client_name: "Acme", amount: 300, receivable: @ar, revenue: @sales, date: Date.new(2026, 4, 10))
    @org.settings.update!(lock_date: LOCK)
  end

  test "the lock date is on or before, and a document says whether it is locked" do
    assert @old.reload.locked?
    assert_not @new.reload.locked?
    assert @org.documents.build(date: LOCK).locked?
    assert_not @org.documents.build(date: LOCK + 1).locked?
    @org.settings.update!(lock_date: nil)
    assert_not @old.reload.locked?
  end

  test "nothing can be created in the locked period, and the message names the date" do
    error = assert_raises(ActiveRecord::RecordInvalid) { create_invoice(@org, client_name: "Acme", amount: 9, receivable: @ar, revenue: @sales, date: Date.new(2026, 3, 30)) }
    assert_match(/locked up to Mar 31, 2026/, error.message)
    assert_raises(ActiveRecord::RecordInvalid) { create_expense(@org, vendor: "Hostco", amount: 9, category: @hosting, bank_account: @bank, date: LOCK) }
    assert_nothing_raised { create_expense(@org, vendor: "Hostco", amount: 9, category: @hosting, bank_account: @bank, date: LOCK + 1) }
  end

  test "a locked document can't be edited, and nothing can be moved into or out of the locked period" do
    assert_raises(ActiveRecord::RecordInvalid) { @old.update_and_repost!(reference: "changed") }
    assert_raises(ActiveRecord::RecordInvalid) { @old.update_and_repost!(date: Date.new(2026, 4, 2)) }
    assert_raises(ActiveRecord::RecordInvalid) { @new.update_and_repost!(date: Date.new(2026, 3, 30)) }
    assert_raises(ActiveRecord::RecordInvalid) { @journal.update_and_repost!(memo: "x") }
    assert_raises(ActiveRecord::RecordInvalid) { @move.update_and_repost!(total: 60) }
    assert_nothing_raised { @new.reload.update_and_repost!(reference: "fine") }
    assert_equal [ Date.new(2026, 3, 10), nil ], [ @old.reload.date, @old.reference ]
  end

  test "what only the kind of document holds is locked too: the bank it was paid from, a transfer's accounts, a journal's cash basis tick" do
    spend = Current.set(importing: true) { create_expense(@org, vendor: "Hostco", amount: 40, category: @hosting, bank_account: @bank, date: Date.new(2026, 3, 25)) }
    assert_raises(ActiveRecord::RecordInvalid) { spend.update_and_repost!(documentable_attributes: { bank_account_id: @savings.id }) }
    assert_raises(ActiveRecord::RecordInvalid) { @move.update_and_repost!(documentable_attributes: { from_bank_account_id: @savings.id, to_bank_account_id: @bank.id }) }
    assert_raises(ActiveRecord::RecordInvalid) { @journal.update_and_repost!(documentable_attributes: { cash_basis: false }) }
    assert_raises(ActiveRecord::RecordInvalid) { @old.update_and_repost!(documentable_attributes: { due_date: Date.new(2031, 5, 5) }) }

    assert_equal @bank, spend.reload.expense.bank_account
    assert_equal @bank, @move.reload.transfer.from_bank_account
    assert @journal.reload.journal_entry.cash_basis
    assert_equal BigDecimal("-40"), @bank.account.reload.balance - (100 - 10 - 50), "the ledger was not reposted"
    assert_nothing_raised { @new.reload.update_and_repost!(documentable_attributes: { due_date: Date.new(2026, 6, 1) }) }
  end

  test "marking a locked invoice as sent is not a change to the books" do
    assert_nothing_raised { @old.invoice.mark_sent! }
  end

  test "a line of a locked document can't be changed, added or removed" do
    line = @old.line_items.first
    assert_not line.update(account: @other)
    assert_match(/locked/, line.errors.full_messages.to_sentence)
    assert_not line.reload.destroy
    assert_not @old.line_items.build(description: "x", quantity: 1, unit_amount: 1, account: @sales).save
    assert_not @journal.journal_entry.lines.first.update(memo: "x")
  end

  test "a locked document can't be voided, approved, sent back to draft or deleted" do
    assert_raises(ActiveRecord::RecordInvalid) { @old.void! }
    assert_raises(ActiveRecord::RecordInvalid) { @draft.approve! }
    assert_raises(ActiveRecord::RecordInvalid) { @journal.unapprove! }
    assert_not @draft.destroy
    assert_not @move.destroy
    assert_equal [ false, true ], [ @old.reload.voided?, @draft.reload.draft? ]
    assert_equal BigDecimal("400"), @ar.reload.balance - 300, "the old invoice's posting is untouched"
  end

  test "a payment can't be dated in the locked period, and one that is can't be removed" do
    assert_not @new.payments.build(organization: @org, amount: 10, paid_on: LOCK, bank_account: @bank).save
    assert_raises(ActiveRecord::RecordInvalid) { @paid.unwind! }
    assert Payment.exists?(@paid.id)

    later = @old.payments.create!(organization: @org, amount: 50, paid_on: Date.new(2026, 4, 5), bank_account: @bank)
    assert later.persisted?, "a locked invoice can still be paid today"
    assert_nothing_raised { later.unwind! }
  end

  test "an import is let through" do
    Current.set(importing: true) do
      assert_nothing_raised { create_expense(@org, vendor: "Hostco", amount: 9, category: @hosting, bank_account: @bank, date: Date.new(2026, 3, 1)) }
      assert_nothing_raised { @old.update_and_repost!(reference: "from Xero") }
    end
  end

  test "a statement import brings in lines for a locked period, but a bank rule does not code them into it" do
    cloud = @org.contacts.create!(name: "Cloudflare", kind: "vendor")
    @org.bank_rules.create!(name: "CF", pattern: "cloudflare", action_kind: "Expense", account: @hosting, auto_apply: true, contact: cloud)
    rows = [ { "date" => "2026-03-20", "amount" => "-20.00", "description" => "CLOUDFLARE MARCH" },
             { "date" => "2026-04-20", "amount" => "-21.00", "description" => "CLOUDFLARE APRIL" } ]
    AuditEvent.delete_all

    result = Imports::BankStatementService.new(rows, bank_account: @bank, organization: @org).call

    assert_equal [ 2, 1 ], [ result.imported, result.rules_applied ]
    march, april = @org.bank_transactions.order(:posted_on).last(2)
    assert_equal [ "unmatched", nil ], [ march.status, march.document ], "left for a person to deal with once the period is opened"
    assert_equal "matched", april.status
    assert_equal Date.new(2026, 4, 20), april.document.date
    assert AuditEvent.exists?(subject_type: "Document", subject_id: april.document.id, action: "created"), "what a rule makes is in the history"
  end

  test "a bank line can't be matched to, or unmatched from, a locked document" do
    spend = Current.set(importing: true) { create_expense(@org, vendor: "Hostco", amount: 40, category: @hosting, bank_account: @bank, date: Date.new(2026, 3, 25)) }
    line  = @org.bank_transactions.create!(bank_account: @bank, posted_on: Date.new(2026, 3, 25), amount: -40, description: "HOSTCO")
    error = assert_raises(Reconciliation::MatchDocument::Mismatch) { Reconciliation::MatchDocument.new(line, spend).call }
    assert_match(/locked/, error.message)

    @org.settings.update!(lock_date: nil)
    Reconciliation::MatchDocument.new(line, spend).call
    @org.settings.update!(lock_date: LOCK)
    assert_raises(ActiveRecord::RecordInvalid, Reconciliation::MatchDocument::Mismatch) { Reconciliation::Unmatch.new(line).call }
    assert_equal spend, line.reload.document
  end

  test "find and recode leaves locked documents alone and says how many" do
    april = create_expense(@org, vendor: "Hostco", amount: 20, category: @hosting, bank_account: @bank, date: Date.new(2026, 4, 3))
    march = Current.set(importing: true) { create_expense(@org, vendor: "Hostco", amount: 30, category: @hosting, bank_account: @bank, date: Date.new(2026, 3, 3)) }
    travel = Plutus::Expense.create!(tenant: @org, name: "Travel")

    result = Recoding.new(organization: @org, account_id: @hosting.id, to_account_id: travel.id).apply!
    assert_equal [ 1, 2 ], [ result.moved, result.locked ]      # the journal's line and March's expense stay
    assert_equal travel, april.reload.line_items.first.account
    assert_equal @hosting, march.reload.line_items.first.account
  end

  test "the lock date itself is a date or nothing" do
    assert @org.settings.update(lock_date: "")
    assert_nil @org.settings.lock_date
  end
end
