module Reports
  # Assets, liabilities and equity as of a date, a column per date when
  # comparing. Earnings the ledger has accumulated but never closed to an equity
  # account are shown the way Xero shows them: years before the financial year
  # in progress as retained earnings, the year in progress as current year
  # earnings. Nothing is posted; this is presentation only.
  #
  # On cash basis the ledger is read as if invoices and bills posted when they
  # were paid: what they accrued comes out, each payment's share of their lines
  # goes in (CashBasisSource), and journals kept off cash basis reports come
  # out. Receivables and payables read zero; anything else left on them comes
  # off earnings, so the sheet still balances.
  class BalanceSheet < BaseReport
    Row     = Struct.new(:account, :amount, keyword_init: true)
    YearRow = Struct.new(:year, :amount, keyword_init: true)

    def self.as_of? = true
    def self.offers = %i[compare basis zero_rows show_codes decimals]
    def self.sections = %w[Assets Liabilities Equity]

    def initialize(organization:, as_of: Date.current, options: nil, **_)
      super(organization: organization, from: nil, to: as_of, options: options)
    end

    def as_of    = to
    def title    = "Balance sheet"
    def subtitle = "As of #{as_of.strftime('%b %-d, %Y')}"

    # The plain figures are the first column's.
    def asset_rows     = rows_for("Plutus::Asset")
    def liability_rows = rows_for("Plutus::Liability")
    def equity_rows    = rows_for("Plutus::Equity")

    def total_assets      = sum_of("Plutus::Asset", period)
    def total_liabilities = sum_of("Plutus::Liability", period)
    def total_equity      = sum_of("Plutus::Equity", period)

    def retained_earnings     = retained(period)
    def current_year_earnings = current_year(period)
    def current_year_start    = year_start(as_of)

    # Everything the ledger has earned and not closed: prior years plus the year in progress.
    def net_income = retained_earnings + current_year_earnings

    def total_liabilities_and_equity = total_liabilities + total_equity + net_income

    def balanced?
      columns.select(&:period?).all? { |c| (sum_of("Plutus::Asset", c.period) - liabilities_and_equity(c.period)).abs < BigDecimal("0.01") }
    end

    # Retained earnings a financial year at a time, each named for the calendar
    # year it ends in; years that earned nothing are left out.
    def prior_year_rows
      earnings_by_year.select { |r| r.year < year_of(as_of) }.reject { |r| r.amount.zero? }
    end

    def to_table
      statement_table([
        section_row("Assets"),
        *account_rows("Plutus::Asset"),
        sum_row(:subtotal, "Total assets") { |p| sum_of("Plutus::Asset", p) },
        section_row("Liabilities"),
        *account_rows("Plutus::Liability"),
        sum_row(:subtotal, "Total liabilities") { |p| sum_of("Plutus::Liability", p) },
        section_row("Equity"),
        *account_rows("Plutus::Equity"),
        sum_row(:row, "Retained earnings") { |p| retained(p) },
        *year_notes,
        sum_row(:row, "Current year earnings") { |p| current_year(p) },
        sum_row(:subtotal, "Total equity") { |p| sum_of("Plutus::Equity", p) + retained(p) + current_year(p) },
        sum_row(:total, "Total liabilities and equity") { |p| liabilities_and_equity(p) }
      ])
    end

    private

    def end_month = options.fiscal_year_end_month

    def year_start(date) = Period.fiscal_year_start(date, end_month)
    def year_of(date)    = (year_start(date) >> 11).year

    def accounts_of(type)
      @accounts ||= accounts_scope.order(:code, :name).group_by(&:type)
      @accounts[type] || []
    end

    def rows_for(type)
      accounts_of(type).map { |a| Row.new(account: a, amount: balances(period)[a.id]) }.reject { |r| r.amount.zero? }
    end

    def account_rows(type) = shown(accounts_of(type)).map { |a| account_row(a) }

    def sum_of(type, period) = accounts_of(type).sum(BigDecimal("0")) { |a| balances(period)[a.id] }

    def earned(period)
      sum_of("Plutus::Revenue", period) - sum_of("Plutus::Expense", period) + (cash? ? unrecognised(period) : 0)
    end

    # ── Cash basis ──

    def cash_balances(period)
      totals = ledger_balances(period)
      ledger_balances(period, documents: accrual_only).each { |id, amount| totals[id] -= amount }
      CashBasisSource.new(organization: organization, period: period).settlement_balances.each { |id, amount| totals[id] += amount }
      (@left_on_control ||= {})[period] = control_accounts.sum(BigDecimal("0")) do |account|
        left = totals[account.id]
        totals[account.id] = BigDecimal("0")
        account.type == "Plutus::Asset" ? -left : left
      end
      totals
    end

    # What was on receivables and payables that no invoice, bill or payment
    # explains (a journal, an opening balance): money not yet moved, so not earned.
    def unrecognised(period)
      balances(period)
      @left_on_control[period]
    end

    # What posts on accrual only: every invoice and bill, and journals marked to stay off cash basis reports.
    def accrual_only
      organization.documents.where(documentable_type: %w[Invoice Bill])
                  .or(organization.documents.where(documentable_type: "JournalEntry", documentable_id: JournalEntry.where(cash_basis: false).select(:id)))
    end

    # The receivable and payable accounts: the ones Settings names and any an invoice or bill was posted to.
    def control_accounts
      @control_accounts ||= begin
        mine = organization.documents.select(:documentable_id)
        ids  = [ organization.settings.receivable_account_id, organization.settings.payable_account_id ] +
               Invoice.where(id: mine.where(documentable_type: "Invoice")).distinct.pluck(:receivable_account_id) +
               Bill.where(id: mine.where(documentable_type: "Bill")).distinct.pluck(:payable_account_id)
        Plutus::Account.where(tenant: organization, id: ids.compact.uniq).to_a
      end
    end

    # Earned in the financial year the date falls in, up to the date; and everything earned before that year.
    def current_year(period) = earned(Period.new(from: year_start(period.to), to: period.to))
    def retained(period)     = earned(Period.new(from: nil, to: year_start(period.to) - 1))

    def liabilities_and_equity(period)
      sum_of("Plutus::Liability", period) + sum_of("Plutus::Equity", period) + retained(period) + current_year(period)
    end

    # The breakdown under retained earnings; it only reads clearly beside one date.
    def year_notes
      return [] unless columns.one? && !cash?   # the breakdown is read from the ledger, which is accrual
      prior_year_rows.map { |r| Table::Row.new(kind: :note, cells: (options.show_codes ? [ nil ] : []) + [ r.year.to_s, r.amount ]) }
    end

    def earnings_by_year
      @earnings_by_year ||= begin
        rel = Plutus::Amount.joins(:entry, :account)
                            .where(plutus_accounts: { tenant_id: organization.id, type: %w[Plutus::Revenue Plutus::Expense] })
                            .where(plutus_entries: { date: ..as_of })
        # Shift each date forward so the calendar year it lands in is the one its financial year ends in.
        year = Arel.sql("strftime('%Y', plutus_entries.date, '+#{12 - end_month.to_i} months')")
        signed = Arel.sql(<<~SQL.squish)
          SUM(CASE
                WHEN plutus_accounts.type = 'Plutus::Revenue' AND plutus_amounts.type = 'Plutus::CreditAmount' THEN plutus_amounts.amount
                WHEN plutus_accounts.type = 'Plutus::Revenue' THEN -plutus_amounts.amount
                WHEN plutus_amounts.type = 'Plutus::DebitAmount' THEN -plutus_amounts.amount
                ELSE plutus_amounts.amount
              END * CASE WHEN plutus_accounts.contra THEN -1 ELSE 1 END)
        SQL
        rel.group(year).order(year).pluck(year, signed)
           .map { |y, amt| YearRow.new(year: y.to_i, amount: BigDecimal(amt.to_s).round(2)) }
      end
    end
  end
end
