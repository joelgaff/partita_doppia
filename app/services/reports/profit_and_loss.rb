module Reports
  # The income statement: accounts grouped into the sections Xero uses (see
  # AccountSections), with gross profit after cost of goods sold, operating
  # profit after operating expenses, and net income at the foot.
  class ProfitAndLoss < BaseReport
    Row     = Struct.new(:account, :amount, keyword_init: true)
    Section = Struct.new(:key, :name, :accounts, keyword_init: true)

    def self.offers   = %i[compare split tracking basis budget zero_rows show_codes decimals percent_of_income total ytd]
    def self.sections = AccountSections::SECTIONS.values
    # Whether the report is nothing without a budget (the budget reports) or merely takes one.
    def self.budget_required? = false

    def title = "Profit and loss"

    # The budget shown beside the actual figures: the one chosen, and for a
    # report that is nothing without one, else the organisation's first by name.
    def budget
      return @budget if defined?(@budget)
      @budget   = organization.budgets.find_by(id: options.budget_id) if options.budget_id
      @budget ||= organization.budgets.ordered.first if self.class.budget_required?
      @budget
    end

    # With a budget chosen, each period is followed by what was budgeted for it.
    def columns
      @columns ||= budget ? super.flat_map { |c| c.period? ? [ c, budget_column(c) ] : [ c ] } : super
    end

    # Every section, in statement order, with the accounts that belong to it.
    def sections
      @sections ||= begin
        by_section = accounts.group_by(&:report_section)
        AccountSections::SECTIONS.map { |key, name| Section.new(key: key, name: name, accounts: by_section[key] || []) }
      end
    end

    # The plain figures are the first column's.
    def revenue_rows   = @revenue_rows ||= rows_of("Plutus::Revenue")
    def expense_rows   = @expense_rows ||= rows_of("Plutus::Expense")
    def total_revenue  = sum(:income, period) + sum(:other_income, period)
    def total_expenses = sum(:cost_of_sales, period) + sum(:operating_expense, period) + sum(:other_expense, period)

    def gross_profit     = gross(period)
    def operating_profit = operating(period)
    def net_profit       = net(period)
    def net_income       = net_profit   # the check figure other reports use

    # A section prints when it has a row to show; gross profit when there is a
    # cost of goods sold to take off, operating profit when something follows it.
    def to_table
      shown    = sections.to_h { |s| [ s.key, shown(s.accounts) ] }
      block    = ->(key) { shown[key].any? || key == :income ? section_rows(sections.find { |s| s.key == key }, shown[key]) : [] }
      below    = shown[:other_income].any? || shown[:other_expense].any?
      statement_table([
        *block.(:income),
        *block.(:cost_of_sales),
        *(shown[:cost_of_sales].any? ? [ sum_row(:total, "Gross profit") { |p| gross(p) } ] : []),
        *block.(:operating_expense),
        *(below ? [ sum_row(:total, "Operating profit") { |p| operating(p) } ] : []),
        *block.(:other_income),
        *block.(:other_expense),
        sum_row(:total, "Net income") { |p| net(p) }
      ])
    end

    protected

    def percent_base(period) = sum(:income, period)

    # A budget period reads the budget; any other reads the books.
    def balances(period) = period.is_a?(BudgetPeriod) ? budget_balances(period) : super

    def budget_balances(period) = (@budget_balances ||= {})[period] ||= budget.balances(period)

    def budget_column(column, label: "Budget")
      Columns::Column.new(key: "#{column.key}_budget", kind: :period, label: label,
                          period: BudgetPeriod.new(from: column.period.from, to: column.period.to))
    end

    private

    def accounts = @accounts ||= accounts_scope.where(type: %w[Plutus::Revenue Plutus::Expense]).order(:code, :name).to_a

    def rows_of(type) = accounts.select { |a| a.type == type }.map { |a| Row.new(account: a, amount: balances(period)[a.id]) }

    def section_rows(section, accounts)
      how = row_settings(section)
      [ section_row(section.name), *accounts.map { |a| account_row(a, **how) },
        sum_row(:subtotal, "Total #{section.name.downcase}", **how) { |p| sum(section.key, p) } ]
    end

    # What a subclass wants its `cell` told about the rows of a section.
    def row_settings(_section) = {}

    def sum(key, period)
      sections.find { |s| s.key == key }.accounts.sum(BigDecimal("0")) { |a| balances(period)[a.id] }
    end

    def gross(period)     = sum(:income, period) - sum(:cost_of_sales, period)
    def operating(period) = gross(period) - sum(:operating_expense, period)
    def net(period)       = operating(period) + sum(:other_income, period) - sum(:other_expense, period)
  end
end
