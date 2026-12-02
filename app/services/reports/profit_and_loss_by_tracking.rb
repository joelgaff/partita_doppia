module Reports
  # Profit & Loss with one column per option of a tracking category, plus
  # "Unassigned". Built from document lines and journal lines rather than
  # the ledger, because tracking lives on lines; the ledger's own P&L is the
  # check figure (the report shows both totals).
  class ProfitAndLossByTracking < BaseReport
    Row = Struct.new(:account, :by_option, :total, keyword_init: true)
    UNASSIGNED = :unassigned

    def initialize(organization:, category:, from: nil, to: nil)
      super(organization: organization, from: from, to: to)
      @category = category
    end
    attr_reader :category

    def columns = category.options.to_a + [ UNASSIGNED ]

    def revenue_rows = rows_for("Plutus::Revenue")
    def expense_rows = rows_for("Plutus::Expense")

    def column_total(rows, column) = rows.sum { |r| r.by_option[column] || BigDecimal("0") }
    def net_income(column)         = column_total(revenue_rows, column) - column_total(expense_rows, column)
    def total_revenue              = revenue_rows.sum(&:total)
    def total_expenses             = expense_rows.sum(&:total)
    def ledger_net_income          = ProfitAndLoss.new(organization: organization, from: from, to: to).net_income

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
        LineSource.new(organization: organization, period: period).each do |line|
          option = options.values_at(*line.tracking_option_ids).compact.first || UNASSIGNED
          cells[line.account.id][option] += line.amount
        end
        cells
      end
    end
  end
end
