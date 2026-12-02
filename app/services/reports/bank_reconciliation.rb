module Reports
  # One bank account as at a date: the books beside the statement.
  #
  #   balance in the books
  #   + outstanding payments        (in the books, not yet on the statement)
  #   - outstanding receipts
  #   + statement lines not yet reconciled   (on the statement, not yet in the books)
  #   = the statement balance to expect
  #
  # and the difference from the statement balance itself: the one entered, the
  # bank's own from the feed, or the imported lines added up (see
  # Reconciliation::Summary). Everything is in the statement's sign.
  #
  # Money in the books from before the account's first statement line is taken
  # as cleared: nothing was imported that could have matched it.
  class BankReconciliation < BaseReport
    Item = Struct.new(:date, :description, :reference, :amount, :record, keyword_init: true)
    SOURCES = { given: "entered", feed: "from the bank feed", lines: "imported lines added up" }.freeze

    def self.as_of?   = true
    def self.offers   = %i[decimals]
    def self.defaults = { preset: nil }

    def initialize(organization:, bank_account:, options:, statement_balance: nil, detail: false)
      super(organization: organization, options: options)
      @bank, @detail = bank_account, detail
      @entered = BigDecimal(statement_balance.to_s.delete(",$ "), exception: false) if statement_balance.present?
    end
    attr_reader :detail

    def bank_account = @bank
    def as_of        = to
    def title        = "Bank reconciliation"
    def subtitle     = "#{@bank.display_name.sub(' — ', ' ')} · As at #{as_of.strftime('%b %-d, %Y')}"
    def columns      = []

    def book_balance = @book_balance ||= Reconciliation::Summary.book_balance(@bank, as_of: as_of)

    def statement_balance = statement.first
    def statement_source  = statement.last

    def outstanding_payments = outstanding.select { |o| o.side == :credit }.map(&:item)
    def outstanding_receipts = outstanding.select { |o| o.side == :debit }.map(&:item)

    # Statement lines up to the date that nothing in the books answers yet, for what is left of each.
    def unreconciled
      @unreconciled ||= lines.where(status: "unmatched", posted_on: ..as_of).includes(:payments, :document).order(:posted_on, :id).map do |line|
        left = line.amount.negative? ? -line.remaining : line.remaining
        Item.new(date: line.posted_on, description: line.display_payee, reference: line.reference.presence, amount: left, record: line)
      end
    end

    # Lines matched in the month the date falls in.
    def reconciled
      @reconciled ||= lines.where(status: "matched", posted_on: as_of.beginning_of_month..as_of).order(:posted_on, :id).map do |line|
        Item.new(date: line.posted_on, description: line.display_payee, reference: line.reference.presence, amount: line.amount, record: line)
      end
    end

    def expected_statement_balance
      book_balance + outstanding_payments.sum(BigDecimal("0"), &:amount) - outstanding_receipts.sum(BigDecimal("0"), &:amount) + unreconciled.sum(BigDecimal("0"), &:amount)
    end

    def difference  = statement_balance - expected_statement_balance
    def reconciled? = difference.zero?

    def to_table
      line  = ->(kind, label, amount) { Table::Row.new(kind: kind, cells: [ nil, label, nil, amount ]) }
      total = ->(items) { items.sum(BigDecimal("0"), &:amount) }
      rows  = [ line.(:row, "Balance in the books", book_balance),
                line.(:row, "Plus outstanding payments", total.(outstanding_payments)),
                line.(:row, "Less outstanding receipts", total.(outstanding_receipts)),
                line.(:row, "Plus statement lines not yet reconciled", total.(unreconciled)),
                line.(:subtotal, "Statement balance expected", expected_statement_balance),
                line.(:row, "Statement balance (#{SOURCES.fetch(statement_source)})", statement_balance),
                line.(:total, "Difference", difference) ]
      rows = detail_rows + rows if detail
      Table.new(title: title, subtitle: subtitle, rows: rows,
                columns: [ Table::Column.new(label: "Date", type: :text), Table::Column.new(label: "Description", type: :text, source: :record),
                           Table::Column.new(label: "Reference", type: :text), Table::Column.new(label: "Amount", type: :money) ])
    end

    private

    Outstanding = Struct.new(:item, :side)

    def lines = @bank.bank_transactions

    def statement
      @statement ||= @entered ? [ @entered, :given ] : Reconciliation::Summary.statement_balance(@bank, as_of: as_of)
    end

    # Postings to the bank's ledger account, from the first statement line's
    # date to the date asked, that no statement line is matched to.
    def outstanding
      @outstanding ||= begin
        first = lines.minimum(:posted_on)
        return @outstanding = [] if first.nil? || first > as_of
        linked  = lines.where.not(document_id: nil).pluck(:document_id).to_set
        amounts = Plutus::Amount.where(account_id: @bank.account_id).joins(:entry).includes(:entry)
                                .where(plutus_entries: { date: first..as_of }).order("plutus_entries.date", "plutus_entries.id").to_a
        load_documents(amounts.map(&:entry).uniq)
        amounts.filter_map do |amount|
          record = amount.entry.commercial_document
          next if record.is_a?(Payment) ? record.bank_transaction_id.present? : linked.include?(record&.id)
          document = record.is_a?(Payment) ? record.document : record
          label = document && (record.is_a?(Payment) ? "Payment · #{document.label}" : document.label)
          item = Item.new(date: amount.entry.date, description: label || amount.entry.description,
                          reference: document&.reference.presence, amount: amount.amount, record: record)
          Outstanding.new(item, amount.is_a?(Plutus::DebitAmount) ? :debit : :credit)
        end
      end
    end

    def detail_rows
      section = ->(heading, items) {
        next [] if items.empty?
        [ Table::Row.new(kind: :section, cells: [ nil, heading, nil, nil ]),
          *items.map { |i| Table::Row.new(kind: :row, record: i.record, cells: [ i.date, i.description, i.reference, i.amount ]) },
          Table::Row.new(kind: :subtotal, cells: [ nil, "Total", nil, items.sum(BigDecimal("0"), &:amount) ]) ]
      }
      section.("Outstanding payments", outstanding_payments) + section.("Outstanding receipts", outstanding_receipts) +
        section.("Statement lines not yet reconciled", unreconciled) +
        section.("Reconciled statement lines, #{as_of.strftime('%b %Y')}", reconciled) +
        [ Table::Row.new(kind: :section, cells: [ nil, "Summary", nil, nil ]) ]
    end
  end
end
