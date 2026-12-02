module Reports
  # The books read line by line rather than from the ledger: every document
  # line and journal line on a posted document in the period, with what the
  # ledger doesn't keep (tracking, contact). A report reads from here when it
  # filters by either. Control legs (bank, receivables, payables, tax accounts)
  # are not lines and never appear.
  class LineSource
    include Enumerable

    Line = Struct.new(:account, :date, :amount, :tracking_option_ids, :contact_id, :document, :tax_rate, :taxable, keyword_init: true)

    PURCHASES = %w[Bill Expense].freeze
    LINED     = %w[Invoice Bill Expense Deposit].freeze

    def initialize(organization:, period:, tracking_option_ids: [], account_ids: [], contact_id: nil)
      @organization, @period = organization, period
      @tracking_option_ids, @account_ids, @contact_id = tracking_option_ids, account_ids, contact_id
    end

    def each(&block) = lines.each(&block)

    # { account_id => amount }, signed the way the account reads, zero when absent.
    def balances
      each_with_object(Hash.new(BigDecimal("0"))) { |line, totals| totals[line.account.id] += line.amount }
    end

    private

    attr_reader :organization, :period

    def lines
      @lines ||= impossible_filter? ? [] : all_lines.select { |line| wanted?(line) }
    end

    def all_lines = document_lines(LINED) + journal_lines

    def documents
      scope = organization.documents.posted
      scope = scope.where(date: period.from..) if period.from
      scope = scope.where(date: ..period.to)   if period.to
      scope = scope.where(contact_id: @contact_id) if @contact_id
      scope
    end

    # A sales line credits its account and a purchase line debits it. Tax with
    # no account of its own is part of the line, as it is in the ledger.
    def document_lines(types)
      LineItem.where(lineable_type: "Document", lineable_id: documents.where(documentable_type: types).select(:id))
              .includes(:account, :tax_rate, :lineable, :tracking_selections)
              .map do |item|
        document = item.lineable
        build(item, document, **side(document, net_of(item, document)))
      end
    end

    # What a line puts on its own account: its amount, plus tax that has no account to go to.
    def net_of(item, document) = folds_tax?(item, document) ? item.amount + item.tax_total : item.amount

    def side(document, amount)
      document.documentable_type.in?(PURCHASES) ? { debit: amount, credit: 0 } : { debit: 0, credit: amount }
    end

    def journal_lines
      entries = journals.index_by(&:documentable_id)
      JournalLine.where(journal_entry_id: entries.keys).includes(:account, :tracking_selections).map do |line|
        build(line, entries[line.journal_entry_id], debit: line.debit_amount, credit: line.credit_amount)
      end
    end

    def journals = documents.journal_entries

    def folds_tax?(item, document)
      rate = item.tax_rate or return false
      case document.documentable_type
      when *PURCHASES then rate.asset_account_id.nil?
      when "Deposit"  then rate.liability_account_id.nil? && rate.asset_account_id.nil?
      else false
      end
    end

    def build(line, document, debit:, credit:, account: line.account, date: document.date)
      Line.new(account: account, date: date, amount: signed(account, debit: debit, credit: credit),
               tracking_option_ids: line.tracking_selections.map(&:tracking_option_id),
               contact_id: document.contact_id, document: document,
               tax_rate: line.try(:tax_rate), taxable: line.respond_to?(:tax_rate))   # a journal line carries no tax rate to compare
    end

    # An amount the way its account reads: an asset or expense grows with a debit.
    def signed(account, debit:, credit:)
      BaseReport::DEBIT_NORMAL.include?(account.type) ^ account.contra ? debit - credit : credit - debit
    end

    def wanted?(line)
      return false if @account_ids.any? && !@account_ids.include?(line.account.id)
      tracking_filters.all? do |filter|
        filter[:options].intersect?(line.tracking_option_ids) || (filter[:unassigned] && !filter[:all].intersect?(line.tracking_option_ids))
      end
    end

    # One filter per category named: the options chosen from it, whether lines
    # with none of its options are wanted ("none:<category id>"), and all its
    # options to tell. A line must pass every category's filter.
    def tracking_filters
      @tracking_filters ||= begin
        chosen     = @tracking_option_ids.grep(Integer)
        unassigned = @tracking_option_ids.grep(String).map { |f| f.delete_prefix("none:").to_i }
        categories = organization.tracking_categories.includes(:options)
        categories.filter_map do |category|
          all     = category.options.map(&:id)
          options = all & chosen
          next if options.empty? && unassigned.exclude?(category.id)
          { options: options, unassigned: unassigned.include?(category.id), all: all }
        end
      end
    end

    # A filter was asked for and none of it is this organisation's: nothing matches, rather than everything.
    def impossible_filter? = @tracking_option_ids.any? && tracking_filters.empty?
  end
end
