module Budgets
  # A budget laid out the way the Budget Manager shows it: the profit and loss
  # accounts by section down the side, months across, with totals. The edit
  # page and the export both read from it.
  class Grid
    Section = Struct.new(:key, :name, :accounts, keyword_init: true)
    EXPENSES = %i[cost_of_sales operating_expense other_expense].freeze
    MAX_MONTHS = 24   # the most one page shows, and so the most one save takes

    attr_reader :budget, :months

    # Opens on the financial year holding today, or on the budget's first
    # month when its figures lie outside that year.
    def initialize(budget, start: nil, months: 12, today: Date.current)
      @budget = budget
      first   = (start || default_start(today)).beginning_of_month
      @months = Array.new(months.to_i.clamp(1, MAX_MONTHS)) { |i| first >> i }
    end

    # Sections with an account to show, in statement order. An archived
    # account stays off unless the budget holds a figure for it.
    def sections
      @sections ||= begin
        accounts = Plutus::Account.where(tenant: budget.organization, type: AccountSections::SIDES.keys).order(:code, :name)
                                  .select { |a| a.archived_at.nil? || budgeted_ids.include?(a.id) }.group_by(&:report_section)
        AccountSections::SECTIONS.filter_map { |key, name| Section.new(key: key, name: name, accounts: accounts[key]) if accounts[key] }
      end
    end

    def accounts = sections.flat_map(&:accounts)

    # The figure in a cell, or nil when it is empty.
    def amount(account, month) = cells[[ account.id, month ]]

    def row_total(account)            = months.sum(zero) { |m| amount(account, m) || zero }
    def section_total(section, month) = section.accounts.sum(zero) { |a| amount(a, month) || zero }
    def section_row_total(section)    = months.sum(zero) { |m| section_total(section, m) }

    # Income less every kind of expense.
    def net(month) = sections.sum(zero) { |s| s.key.in?(EXPENSES) ? -section_total(s, month) : section_total(s, month) }
    def net_total  = months.sum(zero) { |m| net(m) }

    private

    def zero = BigDecimal("0")

    def cells
      @cells ||= budget.lines.where(month: months.first..months.last).to_h { |line| [ [ line.account_id, line.month ], line.amount ] }
    end

    def budgeted_ids = @budgeted_ids ||= budget.lines.distinct.pluck(:account_id).to_set

    def default_start(today)
      year = budget.organization.settings.financial_year_start(today)
      span = budget.months
      span.nil? || span.cover?(year) || (year..(year >> 11)).cover?(span.first) ? year : span.first
    end
  end
end
