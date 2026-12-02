module Reports
  class TrialBalance < BaseReport
    Row = Struct.new(:account, :debit, :credit, keyword_init: true)

    def self.offers = %i[show_codes decimals]

    def title = "Trial balance"

    def to_table
      money = ->(amount) { amount.zero? ? nil : amount }
      Table.new(title: title, subtitle: subtitle,
                columns: lead_columns + [ Table::Column.new(label: "Type", type: :text),
                                          Table::Column.new(label: "Debit", type: :money, source: columns.first),
                                          Table::Column.new(label: "Credit", type: :money, source: columns.first) ],
                rows: rows.map { |r| Table::Row.new(kind: :row, account: r.account, cells: lead(r.account.code, r.account.name) + [ r.account.type.demodulize, money.(r.debit), money.(r.credit) ]) } +
                      [ Table::Row.new(kind: :total, cells: lead(nil, "Totals") + [ nil, total_debit, total_credit ]) ])
    end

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
