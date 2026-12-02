module Reports
  # Account transactions (Xero's name; the page still answers at
  # /reports/general_ledger): every posting to the accounts asked for, a block
  # an account with its opening balance, a running balance and its closing
  # balance. With no account named it is every account that has a balance or a
  # posting: the general ledger in detail. Each posting says where it came
  # from and carries the document behind it.
  #
  # With a tracking or contact filter the postings are the lines carrying it
  # (LineSource), so control legs (bank, receivables, payables) drop out.
  class GeneralLedger < BaseReport
    Line  = Struct.new(:date, :entry, :document, :source, :description, :reference, :contact, :debit, :credit, :running_balance, keyword_init: true)
    Block = Struct.new(:account, :opening, :lines, :closing, keyword_init: true)

    def self.offers = %i[tracking decimals]

    def initialize(organization:, account: nil, accounts: nil, from: nil, to: nil, options: nil)
      super(organization: organization, from: from, to: to, options: options)
      @asked = accounts.presence || [ account ].compact
    end

    def title = "Account transactions"

    def subtitle
      one = @asked.one? ? [ @asked.first.code, @asked.first.name ].compact_blank.join(" ") : nil
      [ one, period.label ].compact.join(" · ")
    end

    # The accounts named, or every account when none was; a block for each
    # that has something to show (one asked for alone always shows).
    def blocks
      @blocks ||= begin
        accounts = @asked.presence || accounts_scope.order(:type, :code, :name).to_a
        by_account = postings(accounts).group_by { |p| p[:account_id] }
        opening = opening_balances(accounts)
        accounts.filter_map do |account|
          running = opening[account.id]
          lines = (by_account[account.id] || []).map do |p|
            running += debit_grows?(account) ? p[:debit] - p[:credit] : p[:credit] - p[:debit]
            Line.new(**p.except(:account_id), running_balance: running)
          end
          next if lines.empty? && opening[account.id].zero? && !@asked.one?
          Block.new(account: account, opening: opening[account.id], lines: lines, closing: running)
        end
      end
    end

    # The single account's ledger, for callers that ask about one.
    def account         = @asked.first
    def lines           = blocks.first&.lines || []
    def opening_balance = blocks.first&.opening || BigDecimal("0")
    def closing_balance = blocks.first&.closing || BigDecimal("0")

    def to_table
      Table.new(title: title, subtitle: subtitle,
                columns: [ Table::Column.new(label: "Date", type: :text), Table::Column.new(label: "Source", type: :text),
                           Table::Column.new(label: "Description", type: :text, source: :record), Table::Column.new(label: "Reference", type: :text),
                           Table::Column.new(label: "Contact", type: :text), Table::Column.new(label: "Debit", type: :money),
                           Table::Column.new(label: "Credit", type: :money), Table::Column.new(label: "Balance", type: :money) ],
                rows: blocks.flat_map { |block| block_rows(block, heading: blocks.many? || !@asked.one?) })
    end

    private

    def block_rows(block, heading:)
      money = ->(amount) { amount.zero? ? nil : amount }
      edge  = ->(kind, label, amount) { Table::Row.new(kind: kind, account: block.account, cells: [ nil, nil, label, nil, nil, nil, nil, amount ]) }
      [ (Table::Row.new(kind: :section, cells: [ [ block.account.code, block.account.name ].compact_blank.join(" ") ] + Array.new(7)) if heading),
        edge.(:note, "Opening balance", block.opening),
        *block.lines.map { |l|
          Table::Row.new(kind: :row, record: l.document,
                         cells: [ l.date, l.source, l.description, l.reference, l.contact, money.(l.debit), money.(l.credit), l.running_balance ])
        },
        edge.(heading ? :subtotal : :total, "Closing balance", block.closing) ].compact
    end

    def postings(accounts) = line_filtered? ? line_postings(accounts) : ledger_postings(accounts)

    # Everything posted to these accounts in the window, oldest first, with the
    # document or payment behind each entry loaded in a few queries.
    def ledger_postings(accounts)
      amounts = Plutus::Amount.where(account_id: accounts.map(&:id)).joins(:entry).includes(:entry)
      amounts = amounts.where(plutus_entries: { date: period.from.. }) if period.from
      amounts = amounts.where(plutus_entries: { date: ..period.to })   if period.to
      amounts = amounts.order("plutus_entries.date", "plutus_entries.id", "plutus_amounts.id").to_a
      load_documents(amounts.map(&:entry).uniq)
      amounts.map do |amount|
        record   = amount.entry.commercial_document
        document = record.is_a?(Payment) ? record.document : record
        debit    = amount.is_a?(Plutus::DebitAmount)
        { account_id: amount.account_id, date: amount.entry.date, entry: amount.entry, document: record,
          source: EntrySource.label_for(record), description: amount.entry.description,
          reference: document&.reference, contact: document&.contact&.name,
          debit: debit ? amount.amount : BigDecimal("0"), credit: debit ? BigDecimal("0") : amount.amount }
      end
    end

    def load_documents(entries)
      ActiveRecord::Associations::Preloader.new(records: entries, associations: :commercial_document).call
      records = entries.map(&:commercial_document).compact
      ActiveRecord::Associations::Preloader.new(records: records.grep(Payment), associations: { document: %i[contact documentable] }).call
      ActiveRecord::Associations::Preloader.new(records: records.grep(Document), associations: %i[contact documentable]).call
    end

    def line_postings(accounts)
      line_source(period, accounts).sort_by { |line| [ line.date, line.document.id ] }.map do |line|
        natural = debit_grows?(line.account) ? :debit : :credit
        side    = line.amount.negative? ? (natural == :debit ? :credit : :debit) : natural
        { account_id: line.account.id, date: line.date, entry: nil, document: line.document,
          source: EntrySource.label_for(line.document), description: line.document.label,
          reference: line.document.reference, contact: line.document.contact&.name,
          debit: side == :debit ? line.amount.abs : BigDecimal("0"), credit: side == :credit ? line.amount.abs : BigDecimal("0") }
      end
    end

    def opening_balances(accounts)
      return Hash.new(BigDecimal("0")) unless period.from
      before = Period.new(from: nil, to: period.from - 1)
      line_filtered? ? line_source(before, accounts).balances : balances(before)
    end

    def line_source(period, accounts)
      LineSource.new(organization: organization, period: period, tracking_option_ids: options.tracking_option_ids,
                     contact_id: options.contact_id, account_ids: accounts.map(&:id))
    end
  end
end
