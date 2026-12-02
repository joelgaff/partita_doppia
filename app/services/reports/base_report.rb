module Reports
  # What every report shares: the organisation, the options it was asked for,
  # the columns those make, and a balance for every account in each column.
  #
  # A report built with `options:` follows them. One built with bare dates
  # (`from:`/`to:`, either may be nil) is a single column over those dates.
  class BaseReport
    DEBIT_NORMAL = %w[Plutus::Asset Plutus::Expense].freeze
    PERCENTS     = %i[percent variance_percent].freeze   # the column kinds that read as a percentage

    # A point-in-time report (a balance sheet) reads everything up to a date.
    def self.as_of? = false

    # What it opens on when nothing is asked for (see Options): today for a
    # point-in-time report, otherwise the usual range unless the report says.
    def self.defaults = as_of? ? { preset: nil } : {}

    # The toolbar settings a report understands (see Options): :compare, :split,
    # :tracking, :basis, :budget, :zero_rows, :show_codes, :decimals, :percent_of_income,
    # :total, :ytd. Every report takes dates.
    def self.offers = %i[decimals]
    def self.offers?(feature) = offers.include?(feature)

    # The headings of the sections its table has, for a saved report that hides some.
    def self.sections = []

    def initialize(organization:, from: nil, to: nil, options: nil)
      @organization = organization
      @given   = options
      @from = options ? (self.class.as_of? ? nil : options.from) : from
      @to   = options ? options.to : to
    end

    attr_reader :organization, :from, :to

    # Bare dates still get the display settings' defaults.
    def options = @given || (@blank ||= Options.new)

    def columns
      @columns ||= if @given then Columns.build(@given, as_of: self.class.as_of?)
      else [ Columns::Column.new(key: "p0", kind: :period, label: period.label, period: period) ]
      end
    end

    # The report's first column: the period the plain figures are for.
    def period = @period ||= @given ? columns.first.period : Period.new(from: from, to: to)

    def title    = self.class.name.demodulize.titleize.capitalize
    # The dates asked for: the whole range, however it is cut into columns.
    def subtitle = @given && !self.class.as_of? ? @given.period.label : period.label

    # "Cash basis" or "Accrual basis", for a report that can be either.
    def basis_label = self.class.offers?(:basis) ? "#{options.basis.capitalize} basis" : nil
    # What goes under the title: the dates, then the basis.
    def heading     = [ subtitle, basis_label ].compact.join(" · ")

    protected

    # { account_id => balance } for everything posted within the period, signed
    # the way the account reads (an expense grows with debits, revenue with
    # credits, a contra account the other way). One grouped query per period,
    # kept for the life of the report; accounts with nothing posted read zero.
    # With a tracking or contact filter on, the figures come from the lines;
    # on cash basis they come from the lines as money moved (CashBasisSource).
    def balances(period)
      (@balances ||= {})[period] ||= if cash? then cash_balances(period)
      elsif line_filtered? then line_balances(period)
      else ledger_balances(period)
      end
    end

    def line_filtered? = options.filtered_by_tracking? || options.contact_id.present?
    def cash?          = self.class.offers?(:basis) && options.cash?
    def cash_balances(period) = line_balances(period, CashBasisSource)

    # { account_id => [ debits, credits ] } posted within the period: the two
    # sides apart, where `balances` nets them. One grouped query, kept.
    def sides(period)
      (@sides ||= {})[period] ||= begin
        rel = Plutus::Amount.joins(:entry, :account).where(plutus_accounts: { tenant_id: organization.id })
        rel = rel.where(plutus_entries: { date: period.from.. }) if period.from
        rel = rel.where(plutus_entries: { date: ..period.to })   if period.to
        rel.group("plutus_amounts.account_id", "plutus_amounts.type").sum(:amount)
           .each_with_object(Hash.new { |h, k| h[k] = [ BigDecimal("0"), BigDecimal("0") ] }) do |((account_id, side), amount), totals|
          totals[account_id][side == "Plutus::DebitAmount" ? 0 : 1] += amount
        end
      end
    end

    # Everything before the period starts; nil when it has no start.
    def before(period) = period.from && Period.new(from: nil, to: period.from - 1)

    # Loads the document or payment behind each ledger entry, and what a
    # report shows of it, in a query a kind rather than one an entry.
    def load_documents(entries)
      ActiveRecord::Associations::Preloader.new(records: entries, associations: :commercial_document).call
      records = entries.map(&:commercial_document).compact
      ActiveRecord::Associations::Preloader.new(records: records.grep(Payment), associations: { document: %i[contact documentable] }).call
      ActiveRecord::Associations::Preloader.new(records: records.grep(Document), associations: %i[contact documentable]).call
    end

    # A column's figure, given a block that answers the amount for any period.
    # Period columns ask it once; the others are worked out from the columns
    # they are `of`. A percentage is nil when there is nothing to divide by.
    # A report may take settings for a row (`how`) and read them in its own `cell`.
    def cell(column, **_how, &amount)
      case column.kind
      when :period   then amount.call(column.period)
      when :variance then amount.call(column.of.first.period) - amount.call(column.of.second.period)
      when :total    then column.of.sum { |c| amount.call(c.period) }
      when :percent
        base = percent_base(column.of.first.period)
        base.nil? || base.zero? ? nil : (amount.call(column.of.first.period) / base * 100).round(1)
      end
    end

    # What a percent column divides by; a report that offers one says.
    def percent_base(_period) = nil

    # Whether a debit makes this account's balance larger.
    def debit_grows?(account) = DEBIT_NORMAL.include?(account.type) ^ account.contra

    def accounts_scope
      scope = Plutus::Account.where(tenant: organization)
      options.account_ids.any? ? scope.where(id: options.account_ids) : scope
    end

    # ── Laying a statement out as a table ──

    def statement_table(rows)
      Table.new(title: title, subtitle: heading, rows: rows, columns: lead_columns + columns.map { |c|
        Table::Column.new(label: c.label, type: c.kind.in?(PERCENTS) ? :percent : :money, source: c)
      })
    end

    def lead_columns
      [ (Table::Column.text("Code") if options.show_codes), Table::Column.text("Account") ].compact
    end

    def section_row(label) = Table::Row.new(kind: :section, cells: lead(nil, label) + columns.map { nil })

    def account_row(account, **how)
      # The row's account is what links a figure to the ledger, and the ledger is accrual.
      Table::Row.new(kind: :row, account: (account unless cash?),
                     cells: lead(account.code, account.name) + columns.map { |c| cell(c, **how) { |p| balances(p)[account.id] } })
    end

    def sum_row(kind, label, **how, &amount)
      Table::Row.new(kind: kind, cells: lead(nil, label) + columns.map { |c| cell(c, **how, &amount) })
    end

    # Accounts worth a row: something in at least one column, unless zero rows are asked for.
    def shown(accounts)
      return accounts if options.zero_rows
      periods = columns.select(&:period?).map(&:period)
      accounts.select { |a| periods.any? { |p| balances(p)[a.id].nonzero? } }
    end

    def lead(code, label) = options.show_codes ? [ code, label ] : [ label ]

    private

    # `documents:` narrows it to what those documents posted.
    def ledger_balances(period, documents: nil)
      rel = Plutus::Amount.joins(:entry, :account).where(plutus_accounts: { tenant_id: organization.id })
      rel = rel.where(plutus_entries: { commercial_document_type: "Document", commercial_document_id: documents.select(:id) }) if documents
      rel = rel.where(plutus_entries: { date: period.from.. }) if period.from
      rel = rel.where(plutus_entries: { date: ..period.to })   if period.to
      sums = rel.group("plutus_amounts.account_id", "plutus_accounts.type", "plutus_accounts.contra", "plutus_amounts.type").sum(:amount)
      sums.each_with_object(Hash.new(BigDecimal("0"))) do |((account_id, account_type, contra, side), amount), totals|
        debit_side = side == "Plutus::DebitAmount"
        grows_on_debit = DEBIT_NORMAL.include?(account_type) ^ ActiveModel::Type::Boolean.new.cast(contra)
        totals[account_id] += grows_on_debit == debit_side ? amount : -amount
      end
    end

    def line_balances(period, source = LineSource)
      source.new(organization: organization, period: period, tracking_option_ids: options.tracking_option_ids,
                     contact_id: options.contact_id).balances
    end
  end
end
