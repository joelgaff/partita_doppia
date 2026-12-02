module Reports
  # A review aid: lines on income and expense accounts that look unlike the
  # rest of their account over the twelve months up to a date. The rules are
  # few and plain, and each flag says which one it tripped:
  #
  # 1. The amount is more than FAR_FROM_MEDIAN times the account's median line.
  # 2. The amount is more than SPREADS standard deviations above its mean.
  # 3. The line's tax rate is not the one nearly all of the account's lines
  #    carry (at least USUAL_SHARE of them).
  #
  # An account needs MIN_LINES lines in the window before it is judged at all.
  class LedgerExceptions < BaseReport
    include ActionView::Helpers::NumberHelper

    Flag = Struct.new(:date, :account, :document, :amount, :reason, keyword_init: true)

    MIN_LINES       = 6
    FAR_FROM_MEDIAN = 5
    SPREADS         = 3
    USUAL_SHARE     = 0.75

    def self.as_of?   = true
    def self.defaults = { preset: nil }

    def title    = "General ledger exceptions"
    def period   = @window ||= Period.new(from: (to << 12) + 1, to: to)
    def subtitle = period.label
    def columns  = []

    def flags
      @flags ||= lines.group_by(&:account).flat_map { |account, mine| mine.size < MIN_LINES ? [] : odd_amounts(account, mine) + odd_tax(account, mine) }
                      .sort_by { |flag| [ flag.date, flag.account.code.to_s ] }
    end

    def to_table
      rows = flags.map do |flag|
        Table::Row.new(kind: :row, record: flag.document, account: flag.account,
                       cells: [ flag.date, [ flag.account.code, flag.account.name ].compact_blank.join(" "), flag.document.label, flag.amount, flag.reason ])
      end
      rows = [ Table::Row.new(kind: :note, cells: [ nil, nil, "Nothing unusual in these twelve months.", nil, nil ]) ] if rows.empty?
      Table.new(title: title, subtitle: subtitle, rows: rows,
                columns: [ Table::Column.new(label: "Date", type: :text), Table::Column.new(label: "Account", type: :text),
                           Table::Column.new(label: "Description", type: :text, source: :record),
                           Table::Column.new(label: "Amount", type: :money), Table::Column.new(label: "Why", type: :text) ])
    end

    private

    def lines
      LineSource.new(organization: organization, period: period).select { |line| line.account.type.in?(%w[Plutus::Revenue Plutus::Expense]) }
    end

    def odd_amounts(account, lines)
      sizes  = lines.map { |line| line.amount.abs }.sort
      median = sizes.size.odd? ? sizes[sizes.size / 2] : (sizes[sizes.size / 2 - 1] + sizes[sizes.size / 2]) / 2
      mean   = sizes.sum / sizes.size
      spread = Math.sqrt(sizes.sum { |s| (s - mean)**2 } / (sizes.size - 1))
      lines.filter_map do |line|
        size = line.amount.abs
        reason = if median.positive? && size > median * FAR_FROM_MEDIAN
          "#{number_to_currency(size)} is #{(size / median).round} times this account's usual #{number_to_currency(median)}"
        elsif spread.positive? && size > mean + SPREADS * spread
          "#{number_to_currency(size)} is far above this account's usual range (around #{number_to_currency(mean)})"
        end
        reason && flag(line, account, reason)
      end
    end

    def odd_tax(account, lines)
      taxable = lines.select(&:taxable)
      return [] if taxable.size < MIN_LINES
      usual, count = taxable.group_by(&:tax_rate).max_by { |_, of| of.size }.then { |rate, of| [ rate, of.size ] }
      return [] if count == taxable.size || count < taxable.size * USUAL_SHARE
      taxable.reject { |line| line.tax_rate == usual }.map do |line|
        flag(line, account, "#{line.tax_rate&.name || 'No tax'}, where this account usually carries #{usual&.name || 'no tax'}")
      end
    end

    def flag(line, account, reason) = Flag.new(date: line.date, account: account, document: line.document, amount: line.amount.abs, reason: reason)
  end
end
