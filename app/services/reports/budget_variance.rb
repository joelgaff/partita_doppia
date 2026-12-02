module Reports
  # Actual against budget for a period: each profit and loss row with what
  # happened, what was planned, the difference and the difference as a percent
  # of the plan. A variance is positive when it is good news: more income than
  # budgeted, or less spent. Year to date adds the same four columns for the
  # financial year so far.
  class BudgetVariance < ProfitAndLoss
    DEFAULTS = { preset: "this_month" }.freeze
    COSTS    = %i[cost_of_sales operating_expense other_expense].freeze

    def self.offers = %i[tracking basis budget zero_rows show_codes decimals ytd]
    def self.budget_required? = true
    def self.defaults = DEFAULTS

    def title = "Budget variance"

    def budget
      return @budget if defined?(@budget)
      @budget = organization.budgets.find_by(id: options.budget_id) || organization.budgets.ordered.first
    end

    def heading = [ budget&.name, super ].compact.join(" · ")

    def columns
      @columns ||= begin
        asked = options.period
        year  = Period.new(from: Period.fiscal_year_start(asked.to, options.fiscal_year_end_month), to: asked.to)
        block("p0", "", asked) + (options.ytd ? block("ytd", "YTD ", year) : [])
      end
    end

    protected

    def cell(column, &amount)
      case column.kind
      when :variance then @costs ? -super : super
      when :variance_percent
        budgeted = amount.call(column.of.second.period)
        return nil if budgeted.zero?
        difference = amount.call(column.of.first.period) - budgeted
        ((@costs ? -difference : difference) / budgeted.abs * 100).round(1)
      else super
      end
    end

    # A budget for one tracking option is compared with that option's lines,
    # unless the report was asked for some other filter.
    def line_filtered? = super || budget&.tracking_option_id.present?

    def line_balances(period, source = LineSource)
      return super if options.filtered_by_tracking? || budget&.tracking_option_id.blank?
      source.new(organization: organization, period: period, tracking_option_ids: [ budget.tracking_option_id ],
                 contact_id: options.contact_id).balances
    end

    private

    def block(key, prefix, period)
      actual   = Columns::Column.new(key: key, kind: :period, label: "#{prefix}Actual", period: period)
      budgeted = budget_column(actual, label: "#{prefix}Budget")
      [ actual, budgeted,
        Columns::Column.new(key: "#{key}_variance", kind: :variance, label: "#{prefix}Variance", of: [ actual, budgeted ]),
        Columns::Column.new(key: "#{key}_variance_pct", kind: :variance_percent, label: "#{prefix}Variance %", of: [ actual, budgeted ]) ]
    end

    # In a section of costs, coming in under budget is the good direction.
    def section_rows(section, accounts)
      @costs = COSTS.include?(section.key)
      super
    ensure
      @costs = false
    end
  end
end
