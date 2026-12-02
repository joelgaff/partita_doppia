module Reports
  # Where the bank balance is heading over the next 7, 30 or 60 days: what the
  # chosen bank accounts hold today, plus invoices owed to you on the day each
  # is due, less bills on theirs. What is already overdue is expected today.
  # Recurring invoices add the runs that will fall due inside the horizon.
  # Drafts and voided documents count for nothing. A guide, not a forecast:
  # it knows only what is in the books.
  class CashProjection
    HORIZONS = [ 7, 30, 60 ].freeze

    Item = Struct.new(:date, :amount, :document, :label, keyword_init: true)
    Week = Struct.new(:from, :to, :items, :incoming, :outgoing, :closing, keyword_init: true)

    attr_reader :organization, :today, :days

    def initialize(organization:, bank_account_ids: nil, days: 30, today: Date.current)
      @organization, @today = organization, today
      @days  = HORIZONS.include?(days.to_i) ? days.to_i : 30
      chosen = organization.bank_accounts.active.where.not(kind: "credit_card").ordered.to_a
      picked = chosen.select { |bank| Array(bank_account_ids).map(&:to_i).include?(bank.id) }
      @bank_accounts = picked.presence || chosen
    end

    attr_reader :bank_accounts

    def horizon = today + days

    def starting_balance = @starting_balance ||= bank_accounts.sum(BigDecimal("0")) { |bank| Reconciliation::Summary.book_balance(bank) }

    # Money expected in (positive) and out (negative), in date order.
    def items
      @items ||= (receivables + payables + recurring).select { |item| item.date <= horizon }.sort_by { |item| [ item.date, item.document.class.name, item.document.id ] }
    end

    def owed_to_you    = items.select { |i| i.amount.positive? }.sum(BigDecimal("0"), &:amount)
    def to_pay         = -items.select { |i| i.amount.negative? }.sum(BigDecimal("0"), &:amount)
    def ending_balance = starting_balance + owed_to_you - to_pay

    # [ date, balance at the end of that day ] for today and each day after.
    def series
      @series ||= begin
        by_day  = items.group_by(&:date).transform_values { |on| on.sum(BigDecimal("0"), &:amount) }
        balance = starting_balance
        (today..horizon).map { |date| [ date, balance += by_day[date] || 0 ] }
      end
    end

    def weeks
      balance = starting_balance
      (today..horizon).each_slice(7).map do |dates|
        mine     = items.select { |item| dates.include?(item.date) }
        incoming = mine.select { |i| i.amount.positive? }.sum(BigDecimal("0"), &:amount)
        outgoing = -mine.select { |i| i.amount.negative? }.sum(BigDecimal("0"), &:amount)
        Week.new(from: dates.first, to: dates.last, items: mine, incoming: incoming, outgoing: outgoing, closing: balance += incoming - outgoing)
      end
    end

    private

    def outstanding(scope) = scope.includes(:contact, :payments, :documentable).select { |doc| doc.balance_due.positive? }

    def receivables
      outstanding(organization.documents.posted.invoices).map do |doc|
        Item.new(date: [ doc.invoice.due_date, today ].max, amount: doc.balance_due, document: doc, label: doc.title)
      end
    end

    def payables
      outstanding(organization.documents.posted.bills).map do |doc|
        Item.new(date: [ doc.bill.due_date || doc.date + Bill::TERMS, today ].max, amount: -doc.balance_due, document: doc, label: doc.title)
      end
    end

    def recurring
      organization.recurring_invoices.active.includes(:contact, line_items: :tax_rate).flat_map do |recurring|
        recurring.runs_until(horizon).map { |run| run + recurring.net_days }.select { |due| due <= horizon }.map do |due|
          Item.new(date: [ due, today ].max, amount: recurring.amount, document: recurring, label: "Recurring invoice · #{recurring.customer_display}")
        end
      end
    end
  end
end
