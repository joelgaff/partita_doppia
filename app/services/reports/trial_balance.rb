module Reports
  class TrialBalance < BaseReport
    Row = Struct.new(:account, :debit, :credit, keyword_init: true)

    # Each account's net movement, in the debit column when debits outweigh
    # credits and in the credit column otherwise.
    def rows
      @rows ||= accounts_scope.order(:type, :code, :name).filter_map do |a|
        balance = balances(period)[a.id]
        next if balance.zero?
        delta = debit_grows?(a) ? balance : -balance
        delta.positive? ? Row.new(account: a, debit: delta, credit: BigDecimal("0"))
                        : Row.new(account: a, debit: BigDecimal("0"), credit: -delta)
      end
    end

    def total_debit  = rows.sum(&:debit)
    def total_credit = rows.sum(&:credit)
    def balanced?    = (total_debit - total_credit).abs < BigDecimal("0.01")
  end
end
