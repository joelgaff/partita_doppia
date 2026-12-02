module Reports
  class ProfitAndLoss < BaseReport
    Row = Struct.new(:account, :amount, keyword_init: true)

    def self.offers = %i[compare split tracking zero_rows show_codes decimals percent_of_income total ytd]
    def self.sections = %w[Revenue Expenses]

    def title = "Profit and loss"

    # The plain figures are the first column's.
    def revenue_rows  = @revenue_rows ||= revenue_accounts.map { |a| Row.new(account: a, amount: balances(period)[a.id]) }
    def expense_rows  = @expense_rows ||= expense_accounts.map { |a| Row.new(account: a, amount: balances(period)[a.id]) }

    def total_revenue  = revenue(period)
    def total_expenses = expenses(period)
    def net_income     = total_revenue - total_expenses

    def to_table
      statement_table([
        section_row("Revenue"),
        *shown(revenue_accounts).map { |a| account_row(a) },
        sum_row(:subtotal, "Total revenue") { |p| revenue(p) },
        section_row("Expenses"),
        *shown(expense_accounts).map { |a| account_row(a) },
        sum_row(:subtotal, "Total expenses") { |p| expenses(p) },
        sum_row(:total, "Net income") { |p| revenue(p) - expenses(p) }
      ])
    end

    protected

    def percent_base(period) = revenue(period)

    private

    def revenue_accounts = accounts_of("Plutus::Revenue")
    def expense_accounts = accounts_of("Plutus::Expense")

    def accounts_of(type)
      @accounts ||= accounts_scope.where(type: %w[Plutus::Revenue Plutus::Expense]).order(:code, :name).group_by(&:type)
      @accounts[type] || []
    end

    def revenue(period)  = revenue_accounts.sum(BigDecimal("0")) { |a| balances(period)[a.id] }
    def expenses(period) = expense_accounts.sum(BigDecimal("0")) { |a| balances(period)[a.id] }
  end
end
