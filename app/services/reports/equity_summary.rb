module Reports
  # Owner's equity over a period: each equity account's opening balance,
  # movement and closing balance, then the earnings the ledger has not closed
  # to an equity account, split as the balance sheet splits them: years before
  # the financial year the period ends in, and that year so far.
  class EquitySummary < BaseReport
    def self.offers = %i[zero_rows show_codes decimals]

    def title = "Owner's equity summary"

    def to_table
      accounts = accounts_scope.where(type: "Plutus::Equity").order(:code, :name).to_a
      rows = accounts.filter_map do |a|
        figures = [ opening_of(a), balances(period)[a.id] ]
        next if figures.all?(&:zero?) && !options.zero_rows
        Table::Row.new(kind: :row, account: a, cells: lead(a.code, a.name) + figures + [ figures.sum ])
      end
      earned = [ [ "Retained earnings", *retained ], [ "Current year earnings", *current_year ] ]
               .map { |label, opening, movement| Table::Row.new(kind: :row, cells: lead(nil, label) + [ opening, movement, opening + movement ]) }
      all    = rows + earned
      total  = (0..2).map { |i| all.sum(BigDecimal("0")) { |r| r.cells[-3 + i] } }
      Table.new(title: title, subtitle: heading, rows: all + [ Table::Row.new(kind: :total, cells: lead(nil, "Total equity") + total) ],
                columns: lead_columns + [ [ "Opening", nil ], [ "Movement", columns.first ], [ "Closing", nil ] ]
                         .map { |label, source| Table::Column.new(label: label, type: :money, source: source) })
    end

    private

    def opening_of(account) = before(period) ? balances(before(period))[account.id] : BigDecimal("0")

    def year_start = @year_start ||= Period.fiscal_year_start(period.to, options.fiscal_year_end_month)

    # Revenue less expenses between two dates (either end open), zero for an empty range.
    def earned(from, to)
      return BigDecimal("0") if from && to && from > to
      totals = balances(Period.new(from: from, to: to))
      @profit_accounts ||= Plutus::Account.where(tenant: organization, type: %w[Plutus::Revenue Plutus::Expense]).pluck(:id, :type)
      @profit_accounts.sum(BigDecimal("0")) { |id, type| type == "Plutus::Revenue" ? totals[id] : -totals[id] }
    end

    # [ opening, movement ]: earnings of the years before the one the period ends in.
    def retained
      start = period.from
      return [ BigDecimal("0"), earned(nil, year_start - 1) ] if start.nil?
      start < year_start ? [ earned(nil, start - 1), earned(start, year_start - 1) ] : [ earned(nil, year_start - 1), BigDecimal("0") ]
    end

    # [ opening, movement ]: the year the period ends in, up to its end.
    def current_year
      start = period.from
      return [ BigDecimal("0"), earned(year_start, period.to) ] if start.nil? || start <= year_start
      [ earned(year_start, start - 1), earned(start, period.to) ]
    end
  end
end
