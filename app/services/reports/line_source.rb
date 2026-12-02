module Reports
  # The books read line by line rather than from the ledger: every document
  # line and journal line on a posted document in the period, with what the
  # ledger doesn't keep (tracking, contact). A report reads from here when it
  # filters by either. Control legs (bank, receivables, payables, tax accounts)
  # are not lines and never appear.
  class LineSource
    include Enumerable

    Line = Struct.new(:account, :date, :amount, :tracking_option_ids, :contact_id, :document, keyword_init: true)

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
      @lines ||= if @tracking_option_ids.any? && wanted_options.empty? then []
      else (document_lines + journal_lines).select { |line| wanted?(line) }
      end
    end

    def documents
      scope = organization.documents.posted
      scope = scope.where(date: period.from..) if period.from
      scope = scope.where(date: ..period.to)   if period.to
      scope = scope.where(contact_id: @contact_id) if @contact_id
      scope
    end

    # A sales line credits its account and a purchase line debits it. Tax with
    # no account of its own is part of the line, as it is in the ledger.
    def document_lines
      LineItem.where(lineable_type: "Document", lineable_id: documents.where(documentable_type: LINED).select(:id))
              .includes(:account, :tax_rate, :lineable, :tracking_selections)
              .map do |item|
        document = item.lineable
        purchase = document.documentable_type.in?(PURCHASES)
        amount   = item.amount
        amount  += item.tax_total if folds_tax?(item, document)
        build(item, document, debit: purchase ? amount : 0, credit: purchase ? 0 : amount)
      end
    end

    def journal_lines
      entries = documents.journal_entries.index_by(&:documentable_id)
      JournalLine.where(journal_entry_id: entries.keys).includes(:account, :tracking_selections).map do |line|
        build(line, entries[line.journal_entry_id], debit: line.debit_amount, credit: line.credit_amount)
      end
    end

    def folds_tax?(item, document)
      rate = item.tax_rate or return false
      case document.documentable_type
      when *PURCHASES then rate.asset_account_id.nil?
      when "Deposit"  then rate.liability_account_id.nil? && rate.asset_account_id.nil?
      else false
      end
    end

    def build(line, document, debit:, credit:)
      account = line.account
      grows_on_debit = BaseReport::DEBIT_NORMAL.include?(account.type) ^ account.contra
      Line.new(account: account, date: document.date, amount: grows_on_debit ? debit - credit : credit - debit,
               tracking_option_ids: line.tracking_selections.map(&:tracking_option_id),
               contact_id: document.contact_id, document: document)
    end

    def wanted?(line)
      return false if @account_ids.any? && !@account_ids.include?(line.account.id)
      wanted_options.all? { |options| options.intersect?(line.tracking_option_ids) }
    end

    # The chosen options, a list per category: a line must carry one from each.
    def wanted_options
      @wanted_options ||= TrackingOption.where(id: @tracking_option_ids, tracking_category: organization.tracking_categories)
                                        .group_by(&:tracking_category_id).values.map { |options| options.map(&:id) }
    end
  end
end
