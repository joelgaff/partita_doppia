module Reports
  # How cash moved, by the account each movement was for. Cash is the bank
  # accounts (checking and savings; a card is a debt, not cash). Every ledger
  # entry that moves cash is put on its other legs: an invoice or bill payment
  # on the lines it paid, pro rata (Reports::CashBasisSource); anything else on
  # the entry's own non-cash legs. Money moved between two bank accounts has no
  # other leg and is not a cash flow. So opening cash plus net cash flows is
  # always closing cash, and `balanced?` says so.
  class CashSummary < BaseReport
    def self.offers   = %i[compare zero_rows show_codes decimals average]
    def self.sections = [ "Income", "Less expenses", "Plus other cash activity", "Summary" ]
    def self.defaults = { preset: "last_month" }

    def title = "Cash summary"

    def columns
      @columns ||= options.average && self.class.offers?(:average) ? super + average_columns(super.first) : super
    end

    def to_table
      statement_table([
        section_row("Income"), *flow_rows(income), sum_row(:subtotal, "Total income") { |p| total(income, p) },
        section_row("Less expenses"), *flow_rows(expenses, -1), sum_row(:subtotal, "Total expenses") { |p| -total(expenses, p) },
        sum_row(:total, "Surplus (deficit)") { |p| surplus(p) },
        section_row("Plus other cash activity"), *flow_rows(other), sum_row(:subtotal, "Total other cash activity") { |p| total(other, p) },
        sum_row(:total, "Net cash flows") { |p| net(p) },
        section_row("Summary"),
        balance_row("Opening balance") { |p| opening(p) },
        balance_row("Plus net cash flows") { |p| net(p) },
        balance_row("Cash balance", kind: :total) { |p| opening(p) + net(p) }
      ])
    end

    # Opening cash plus what the report found is what the bank accounts hold.
    def balanced?
      columns.select(&:period?).all? { |c| opening(c.period) + net(c.period) == cash_at(c.period.to) }
    end

    protected

    def cell(column, **_how, &amount)
      case column.kind
      when :average then (amount.call(year_to_date) / months_so_far).round(2)
      when :variance_percent
        usual = cell(column.of.second, &amount)
        usual.zero? ? nil : ((amount.call(column.of.first.period) - usual) / usual.abs * 100).round(1)
      else super
      end
    end

    # { account_id => cash in less cash out } for the period.
    def effects(period)
      (@effects ||= {})[period] ||= begin
        totals  = Hash.new(BigDecimal("0"))
        paid    = CashBasisSource.new(organization: organization, period: period).by_payment.to_h { |payment, lines| [ payment.id, lines ] }
        entries = cash_entries(period)
        entries.each do |entry|
          lines = entry.commercial_document_type == "Payment" && paid[entry.commercial_document_id]
          if lines
            lines.each { |line| totals[line.account.id] += debit_grows?(line.account) ? -line.amount : line.amount }
          else
            entry.debit_amounts.each  { |a| totals[a.account_id] -= a.amount unless cash_ids.include?(a.account_id) }
            entry.credit_amounts.each { |a| totals[a.account_id] += a.amount unless cash_ids.include?(a.account_id) }
          end
        end
        totals
      end
    end

    def accounts = @accounts ||= accounts_scope.where.not(id: cash_ids.to_a).order(:code, :name).to_a

    def income   = accounts.select { |a| a.type == "Plutus::Revenue" }
    def expenses = accounts.select { |a| a.type == "Plutus::Expense" }
    def other    = accounts.reject { |a| a.type.in?(%w[Plutus::Revenue Plutus::Expense]) }

    def total(group, period) = group.sum(BigDecimal("0")) { |a| effects(period)[a.id] }
    def surplus(period)      = total(income, period) + total(expenses, period)
    def net(period)          = surplus(period) + total(other, period)
    def opening(period)      = period.from ? cash_at(period.from - 1) : BigDecimal("0")

    private

    def average_columns(first)
      average = Columns::Column.new(key: "average", kind: :average, label: "Monthly average (YTD)", of: [ first ])
      [ average, Columns::Column.new(key: "average_variance", kind: :variance_percent, label: "Variance %", of: [ first, average ]) ]
    end

    def cash_ids = @cash_ids ||= organization.bank_accounts.where.not(kind: "credit_card").pluck(:account_id).to_set

    def cash_at(date)
      (@cash_at ||= {})[date] ||= sides(Period.new(from: nil, to: date)).slice(*cash_ids).values.sum(BigDecimal("0")) { |debits, credits| debits - credits }
    end

    def cash_entries(period)
      touching = Plutus::Amount.where(account_id: cash_ids.to_a).select(:entry_id)
      scope = Plutus::Entry.where(id: touching).includes(:debit_amounts, :credit_amounts)
      scope = scope.where(date: period.from..) if period.from
      scope = scope.where(date: ..period.to)   if period.to
      scope.to_a
    end

    def year_to_date = @year_to_date ||= Period.new(from: Period.fiscal_year_start(period.to, options.fiscal_year_end_month), to: period.to)
    def months_so_far = (period.to.year * 12 + period.to.month) - (year_to_date.from.year * 12 + year_to_date.from.month) + 1

    # A row an account with cash to show, reading `sign` times its cash effect.
    def flow_rows(group, sign = 1)
      periods = columns.select(&:period?).map(&:period)
      group.select { |a| options.zero_rows || periods.any? { |p| effects(p)[a.id].nonzero? } }.map do |account|
        Table::Row.new(kind: :row, cells: lead(account.code, account.name) + columns.map { |c| cell(c) { |p| sign * effects(p)[account.id] } })
      end
    end

    # A balance is as at a date: an average or a variance of one means nothing.
    def balance_row(label, kind: :row, &amount)
      Table::Row.new(kind: kind, cells: lead(nil, label) + columns.map { |c| c.period? ? amount.call(c.period) : nil })
    end
  end
end
