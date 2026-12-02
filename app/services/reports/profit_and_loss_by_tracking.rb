module Reports
  # The profit and loss with a column for each option of one tracking
  # category, then the lines carrying none of them, then the total (Xero's
  # "Compare Class" format). Everything else is the profit and loss's: its
  # sections, gross profit, cash basis, and a tracking filter, which here
  # narrows by the other category while this one makes the columns.
  #
  # Figures come from document and journal lines, where tracking lives, read
  # once and dealt into the columns. The plain profit and loss for the same
  # dates is the check figure (`ledger_net_income`).
  class ProfitAndLossByTracking < ProfitAndLoss
    Row = Struct.new(:account, :by_option, :total, keyword_init: true)
    UNASSIGNED = :unassigned

    # A column's "period": the report's dates, for one option's lines.
    class OptionPeriod < Period
      attr_reader :option

      def initialize(from:, to:, option:)
        super(from: from, to: to)
        @option = option
      end

      def ==(other) = other.is_a?(OptionPeriod) && option == other.option && super
      alias eql? ==
      def hash = [ :option, option, from, to ].hash
    end

    def self.offers   = %i[tracking basis zero_rows show_codes decimals]
    def self.defaults = {}

    def initialize(organization:, category:, from: nil, to: nil, options: nil)
      super(organization: organization, from: from, to: to, options: options)
      @category = category
    end
    attr_reader :category

    def title  = "Profit and loss by #{category.name}"
    def budget = nil

    # The whole range asked for: this report has one period, cut by option.
    def period = @period ||= @given ? options.period : Period.new(from: from, to: to)

    # The options shown, in their own order: active ones, and archived ones holding figures.
    def options_shown = @options_shown ||= category.options.sort_by { |o| [ o.position, o.name ] }.select { |o| o.active? || dealt.key?(o) }

    def columns
      @columns ||= (options_shown + [ UNASSIGNED ]).each_with_index.map { |option, i|
        Columns::Column.new(key: "o#{i}", kind: :period, label: option == UNASSIGNED ? "Unassigned" : option.name,
                            period: OptionPeriod.new(from: period.from, to: period.to, option: option))
      } + [ Columns::Column.new(key: "total", kind: :period, label: "Total", period: period) ]
    end

    # ── What it answered before it had sections ──

    def revenue_rows = rows_for("Plutus::Revenue")
    def expense_rows = rows_for("Plutus::Expense")
    def column_total(rows, option) = rows.sum(BigDecimal("0")) { |r| r.by_option[option] || BigDecimal("0") }
    def net_income(option = nil)   = option ? column_total(revenue_rows, option) - column_total(expense_rows, option) : super()
    def total_revenue              = revenue_rows.sum(BigDecimal("0"), &:total)
    def total_expenses             = expense_rows.sum(BigDecimal("0"), &:total)

    # The plain profit and loss's net income for the same dates and basis: the check figure.
    def ledger_net_income
      same = Options.from_params({ from: period.from&.iso8601, to: period.to&.iso8601, basis: options.basis }.compact, defaults: { preset: nil })
      ProfitAndLoss.new(organization: organization, options: same).net_income
    end

    protected

    def balances(period) = period.is_a?(OptionPeriod) ? dealt[period.option] : dealt[:all]

    # Nothing here links to the ledger: a column is one option's lines.
    def account_row(account, **) = super.tap { |row| row.account = nil }

    private

    # { option | :unassigned | :all => { account_id => amount } }: every line
    # in the dates that passes the report's own filter, dealt to the option of
    # this category it carries.
    def dealt
      @dealt ||= begin
        mine  = category.options.index_by(&:id)
        piles = Hash.new { |h, k| h[k] = Hash.new(BigDecimal("0")) }
        piles[:all]
        source = (cash? ? CashBasisSource : LineSource).new(organization: organization, period: period,
                                                            tracking_option_ids: options.tracking_option_ids, contact_id: options.contact_id)
        source.each do |line|
          option = mine.values_at(*line.tracking_option_ids).compact.first || UNASSIGNED
          piles[option][line.account.id] += line.amount
          piles[:all][line.account.id]   += line.amount
        end
        piles
      end
    end

    def rows_for(type)
      accounts.select { |a| a.type == type }.filter_map do |account|
        cells = (options_shown + [ UNASSIGNED ]).to_h { |o| [ o, dealt[o][account.id] ] }.reject { |_, amount| amount.zero? }
        Row.new(account: account, by_option: cells, total: dealt[:all][account.id]) if cells.any?
      end
    end
  end
end
