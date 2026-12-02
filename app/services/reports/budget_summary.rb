module Reports
  # A budget as a report: the profit and loss's sections and totals, with the
  # budget's figures where the books' would be. Opens on this financial year,
  # a column a month.
  class BudgetSummary < ProfitAndLoss
    DEFAULTS = { preset: "this_financial_year", split: "month", total: true }.freeze

    def self.offers = %i[compare split budget zero_rows show_codes decimals total]
    def self.budget_required? = true
    def self.defaults = DEFAULTS

    def title = "Budget summary"

    # The budget asked for, else the organisation's first by name.
    def budget
      return @budget if defined?(@budget)
      @budget = organization.budgets.find_by(id: options.budget_id) || organization.budgets.ordered.first
    end

    def heading = [ budget&.name, super ].compact.join(" · ")

    # Every column is the budget's; there is no actual to put beside it.
    def columns = @columns ||= Columns.build(options)

    protected

    def balances(period) = budget_balances(period)

    # Nothing here has transactions behind it.
    def account_row(account) = super.tap { |row| row.account = nil }
  end
end
