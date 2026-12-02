module Reports
  # Every account's balance as at a date, in the debit column or the credit
  # one. Given a start date as well, it shows how each got there: the balance
  # the range opened with, the range's debits and credits, and the closing
  # balance, which is the trial balance as at the end date.
  class TrialBalance < BaseReport
    Row = Struct.new(:account, :debit, :credit, :opening, :debits, :credits, keyword_init: true)

    def self.offers   = %i[show_codes decimals]
    def self.defaults = { preset: nil }   # opens as at today

    def title    = "Trial balance"
    def subtitle = ranged? ? period.label : "As at #{period.to.strftime('%b %-d, %Y')}"

    def ranged? = period.from.present?

    def to_table
      money  = ->(amount) { amount.zero? ? nil : amount }
      range  = ranged? ? [ "Opening", "Debit", "Credit", "Closing debit", "Closing credit" ] : %w[Debit Credit]
      source = ->(label) { columns.first if ranged? && label.in?(%w[Debit Credit]) }
      detail = ->(r) { ranged? ? [ r.opening, money.(r.debits), money.(r.credits) ] : [] }
      Table.new(title: title, subtitle: subtitle,
                columns: lead_columns + [ Table::Column.new(label: "Type", type: :text) ] +
                         range.map { |label| Table::Column.new(label: label, type: :money, source: source.(label)) },
                rows: rows.map { |r| Table::Row.new(kind: :row, account: r.account, cells: lead(r.account.code, r.account.name) + [ r.account.type.demodulize, *detail.(r), money.(r.debit), money.(r.credit) ]) } +
                      [ Table::Row.new(kind: :total, cells: lead(nil, "Totals") + [ nil, *(ranged? ? [ rows.sum(&:opening), rows.sum(&:debits), rows.sum(&:credits) ] : []), total_debit, total_credit ]) ])
    end

    # Each account's balance as at the end date, in the debit column when
    # debits outweigh credits and the credit column otherwise; with what it
    # opened the range on (debits positive) and the range's two sides.
    def rows
      @rows ||= accounts_scope.order(:type, :code, :name).filter_map do |a|
        debits, credits = sides(period)[a.id]
        opening = before(period) ? sides(before(period))[a.id].then { |d, c| d - c } : BigDecimal("0")
        closing = opening + debits - credits
        next if closing.zero? && opening.zero? && debits.zero? && credits.zero?
        Row.new(account: a, opening: opening, debits: debits, credits: credits,
                debit: closing.positive? ? closing : BigDecimal("0"), credit: closing.negative? ? -closing : BigDecimal("0"))
      end
    end

    def total_debit  = rows.sum(&:debit)
    def total_credit = rows.sum(&:credit)
    def balanced?    = (total_debit - total_credit).abs < BigDecimal("0.01")
  end
end
