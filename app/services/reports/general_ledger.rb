module Reports
  class GeneralLedger < BaseReport
    Line = Struct.new(:date, :entry, :description, :debit, :credit, :running_balance, keyword_init: true)

    def initialize(organization:, account:, from: nil, to: nil, options: nil)
      super(organization: organization, from: from, to: to, options: options)
      @account = account
    end
    attr_reader :account

    def title    = "General ledger"
    def subtitle = "#{[ account.code, account.name ].compact_blank.join(' ')} · #{period.label}"

    def to_table
      money = ->(amount) { amount.zero? ? nil : amount }
      Table.new(title: title, subtitle: subtitle,
                columns: [ Table::Column.new(label: "Date", type: :text), Table::Column.new(label: "Description", type: :text),
                           Table::Column.new(label: "Debit", type: :money), Table::Column.new(label: "Credit", type: :money),
                           Table::Column.new(label: "Balance", type: :money) ],
                rows: [ Table::Row.new(kind: :note, cells: [ nil, "Opening balance", nil, nil, opening_balance ]),
                        *lines.map { |l| Table::Row.new(kind: :row, cells: [ l.date, l.description, money.(l.debit), money.(l.credit), l.running_balance ]) },
                        Table::Row.new(kind: :total, cells: [ nil, "Closing balance", nil, nil, closing_balance ]) ])
    end

    def lines
      @lines ||= begin
        debits  = Plutus::DebitAmount.where(account_id: account.id).includes(entry: :commercial_document)
        credits = Plutus::CreditAmount.where(account_id: account.id).includes(entry: :commercial_document)

        rows = (debits.map { |a| [ :debit, a ] } + credits.map { |a| [ :credit, a ] })
                 .filter { |_, a| in_window?(a.entry) }
                 .sort_by { |_, a| [ a.entry.date || a.entry.created_at.to_date, a.entry.id ] }

        running = opening_balance
        rows.map do |side, amount|
          d = side == :debit  ? amount.amount : BigDecimal("0")
          c = side == :credit ? amount.amount : BigDecimal("0")
          running += debit_normal? ? (d - c) : (c - d)
          Line.new(
            date: amount.entry.date || amount.entry.created_at.to_date,
            entry: amount.entry,
            description: amount.entry.description,
            debit: d, credit: c, running_balance: running
          )
        end
      end
    end

    def opening_balance
      return BigDecimal("0") unless from
      d = Plutus::DebitAmount.joins(:entry).where(account_id: account.id, plutus_entries: { date: ...from }).sum(:amount)
      c = Plutus::CreditAmount.joins(:entry).where(account_id: account.id, plutus_entries: { date: ...from }).sum(:amount)
      debit_normal? ? (d - c) : (c - d)
    end

    def closing_balance = lines.last&.running_balance || opening_balance

    private

    def in_window?(entry)
      d = entry.date || entry.created_at.to_date
      return false if from && d < from
      return false if to   && d > to
      true
    end

    def debit_normal?
      account.is_a?(Plutus::Asset) || account.is_a?(Plutus::Expense)
    end
  end
end
