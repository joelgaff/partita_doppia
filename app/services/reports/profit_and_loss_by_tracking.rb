module Reports
  # Profit & Loss with one column per option of a tracking category, plus
  # "Unassigned". Built from document lines and journal lines rather than
  # the ledger, because tracking lives on lines; the ledger's own P&L is the
  # check figure (the report shows both totals). On cash basis the lines are
  # the ones money moved for (CashBasisSource).
  class ProfitAndLossByTracking < BaseReport
    Row = Struct.new(:account, :by_option, :total, keyword_init: true)
    UNASSIGNED = :unassigned

    def self.offers = %i[basis show_codes decimals]
    def self.sections = %w[Revenue Expenses]

    def initialize(organization:, category:, from: nil, to: nil, options: nil)
      super(organization: organization, from: from, to: to, options: options)
      @category = category
    end
    attr_reader :category

    # One per option, then the lines carrying none. (Not the period columns other reports have.)
    def columns = category.options.to_a + [ UNASSIGNED ]

    def period   = @period ||= Period.new(from: from, to: to)
    def title    = "Profit and loss by #{category.name}"

    def to_table
      blank  = ->(amount) { amount.nil? || amount.zero? ? nil : amount }
      detail = ->(rows) { rows.map { |r| Table::Row.new(kind: :row, account: r.account, cells: lead(r.account.code, r.account.name) + columns.map { |c| blank.(r.by_option[c]) } + [ r.total ]) } }
      total  = ->(kind, label, rows) { Table::Row.new(kind: kind, cells: lead(nil, label) + columns.map { |c| column_total(rows, c) } + [ rows.sum(BigDecimal("0"), &:total) ]) }
      Table.new(title: title, subtitle: heading,
                columns: lead_columns + columns.map { |c| Table::Column.new(label: c == UNASSIGNED ? "Unassigned" : c.name, type: :money) } +
                         [ Table::Column.new(label: "Total", type: :money) ],
                rows: [ Table::Row.new(kind: :section, cells: lead(nil, "Revenue") + Array.new(columns.size + 1)),
                        *detail.(revenue_rows), total.(:subtotal, "Total revenue", revenue_rows),
                        Table::Row.new(kind: :section, cells: lead(nil, "Expenses") + Array.new(columns.size + 1)),
                        *detail.(expense_rows), total.(:subtotal, "Total expenses", expense_rows),
                        Table::Row.new(kind: :total, cells: lead(nil, "Net income") + columns.map { |c| net_income(c) } + [ total_revenue - total_expenses ]) ])
    end

    def revenue_rows = rows_for("Plutus::Revenue")
    def expense_rows = rows_for("Plutus::Expense")

    def column_total(rows, column) = rows.sum { |r| r.by_option[column] || BigDecimal("0") }
    def net_income(column)         = column_total(revenue_rows, column) - column_total(expense_rows, column)
    def total_revenue              = revenue_rows.sum(&:total)
    def total_expenses             = expense_rows.sum(&:total)
    # The plain profit and loss's net income for the same dates and basis: the check figure.
    def ledger_net_income
      same = Options.from_params({ from: period.from&.iso8601, to: period.to&.iso8601, basis: options.basis }.compact, defaults: { preset: nil })
      ProfitAndLoss.new(organization: organization, options: same).net_income
    end

    private

    def rows_for(type)
      accounts = accounts_scope.where(type: type).order(:code, :name).to_a
      accounts.filter_map do |account|
        cells = cells_by_option[account.id] or next
        Row.new(account: account, by_option: cells, total: cells.values.sum)
      end
    end

    # { account_id => { option | :unassigned => amount } } over posted documents in the window.
    def cells_by_option
      @cells ||= begin
        options = category.options.index_by(&:id)
        cells   = Hash.new { |h, k| h[k] = Hash.new(BigDecimal("0")) }
        (cash? ? CashBasisSource : LineSource).new(organization: organization, period: period).each do |line|
          option = options.values_at(*line.tracking_option_ids).compact.first || UNASSIGNED
          cells[line.account.id][option] += line.amount
        end
        cells
      end
    end
  end
end
