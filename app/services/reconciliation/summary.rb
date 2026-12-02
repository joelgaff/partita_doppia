module Reconciliation
  # Per bank account: what the ledger says, what the last statement said, and
  # how much is still waiting in the queue.
  class Summary
    Row = Struct.new(:bank_account, :ledger_balance, :statement_balance, :statement_balance_at, :unmatched_count, :unmatched_total, keyword_init: true) do
      def difference = statement_balance && (statement_balance - ledger_balance)
    end

    def initialize(organization) = @org = organization

    # What the books say a bank account holds, in the sign its statement uses:
    # money in the bank is positive, money owed on a card negative. `as_of`
    # stops at a date; nil is everything posted.
    def self.book_balance(bank, as_of: nil)
      amounts = Plutus::Amount.where(account_id: bank.account_id)
      amounts = amounts.joins(:entry).where(plutus_entries: { date: ..as_of }) if as_of
      sums = amounts.group(:type).sum(:amount)
      (sums["Plutus::DebitAmount"] || 0) - (sums["Plutus::CreditAmount"] || 0)
    end

    # [ balance, source ] for the statement as at a date. The bank's own figure
    # from the feed when there is one, rolled back over the lines that came
    # after the date (:feed); otherwise the imported lines added up (:lines),
    # which is the whole balance only if the import goes back to the start.
    def self.statement_balance(bank, as_of:)
      lines = bank.bank_transactions.where.not(status: "ignored")
      if bank.statement_balance && bank.statement_balance_at
        fed = bank.statement_balance_at.to_date
        return [ bank.statement_balance, :feed ] if as_of >= fed
        [ bank.statement_balance - lines.where(posted_on: (as_of + 1)..fed).sum(:amount), :feed ]
      else
        [ lines.where(posted_on: ..as_of).sum(:amount), :lines ]
      end
    end

    def rows
      counts = @org.bank_transactions.unmatched.group(:bank_account_id).count
      totals = @org.bank_transactions.unmatched.group(:bank_account_id).sum(:amount)
      @org.bank_accounts.active.ordered.includes(:account).map do |bank|
        balance = bank.credit_card? ? -bank.balance : bank.balance   # a card's ledger balance is what we owe; its statement shows that as negative
        Row.new(bank_account: bank, ledger_balance: balance,
                statement_balance: bank.statement_balance, statement_balance_at: bank.statement_balance_at,
                unmatched_count: counts[bank.id] || 0, unmatched_total: totals[bank.id] || BigDecimal("0"))
      end
    end
  end
end
