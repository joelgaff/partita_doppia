module Reports
  # One account month by month: what it opened with, the month's debits and
  # credits, the net movement and what it closed with.
  class AccountSummary < BaseReport
    def initialize(organization:, account:, from: nil, to: nil, options: nil)
      super(organization: organization, from: from, to: to, options: options)
      @account = account
    end
    attr_reader :account

    def title    = "Account summary"
    def subtitle = "#{[ account.code, account.name ].compact_blank.join(' ')} · #{options.period.label}"

    def to_table
      whole   = @given ? options.period : Period.new(from: from, to: to)
      running = before(whole) ? balances(before(whole))[account.id] : BigDecimal("0")
      months  = whole.from ? whole.split("month") : []
      rows = months.map do |month|
        debits, credits = by_month[month.from.strftime("%Y-%m")] || [ BigDecimal("0"), BigDecimal("0") ]
        net     = debit_grows?(account) ? debits - credits : credits - debits
        opening = running
        running += net
        Table::Row.new(kind: :row, cells: [ month.from.strftime("%b %Y"), opening, debits, credits, net, running ])
      end
      sums = [ 2, 3, 4 ].map { |i| rows.sum(BigDecimal("0")) { |r| r.cells[i] } }
      Table.new(title: title, subtitle: subtitle, rows: rows + [ Table::Row.new(kind: :total, cells: [ "Total", nil, *sums, nil ]) ],
                columns: [ Table::Column.new(label: "Month", type: :text) ] +
                         [ "Opening", "Debit", "Credit", "Net movement", "Closing" ].map { |label| Table::Column.new(label: label, type: :money) })
    end

    private

    # { "YYYY-MM" => [ debits, credits ] } for the account, one grouped query.
    def by_month
      @by_month ||= begin
        month = Arel.sql("strftime('%Y-%m', plutus_entries.date)")
        rel   = Plutus::Amount.joins(:entry).where(account_id: account.id)
        rel   = rel.where(plutus_entries: { date: options.period.from.. }) if options.period.from
        rel   = rel.where(plutus_entries: { date: ..options.period.to })
        rel.group(month, "plutus_amounts.type").sum(:amount).each_with_object(Hash.new { |h, k| h[k] = [ BigDecimal("0"), BigDecimal("0") ] }) do |((key, side), amount), totals|
          totals[key][side == "Plutus::DebitAmount" ? 0 : 1] += amount
        end
      end
    end
  end
end
