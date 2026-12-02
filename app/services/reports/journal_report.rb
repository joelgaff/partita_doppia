module Reports
  # Every ledger entry in the period, oldest first, each with its legs: what
  # was debited and what was credited. `source:` narrows it to entries of one
  # kind ("Invoice", "Payment", "Manual journal"...).
  class JournalReport < BaseReport
    Entry = Struct.new(:number, :date, :source, :description, :record, :legs, keyword_init: true)
    Leg   = Struct.new(:account, :debit, :credit, keyword_init: true)

    def initialize(organization:, source: nil, from: nil, to: nil, options: nil)
      super(organization: organization, from: from, to: to, options: options)
      @source = source.presence
    end
    attr_reader :source

    def title    = "Journal report"
    def subtitle = [ source, super ].compact.join(" · ")

    # The kinds of entry the period holds, for the page's picker.
    def sources = all_entries.map(&:source).uniq.sort

    def entries = source ? all_entries.select { |e| e.source == source } : all_entries

    def to_table
      money = ->(amount) { amount.zero? ? nil : amount }
      rows  = entries.flat_map do |entry|
        [ Table::Row.new(kind: :section, record: entry.record, cells: [ entry.date, entry.source, entry.description, nil, nil, nil ]),
          *entry.legs.map { |leg| Table::Row.new(kind: :row, cells: [ nil, nil, nil, [ leg.account.code, leg.account.name ].compact_blank.join(" "), money.(leg.debit), money.(leg.credit) ]) },
          Table::Row.new(kind: :subtotal, cells: [ nil, nil, nil, "Journal #{entry.number}", entry.legs.sum(&:debit), entry.legs.sum(&:credit) ]) ]
      end
      legs = entries.flat_map(&:legs)
      Table.new(title: title, subtitle: subtitle,
                rows: rows + [ Table::Row.new(kind: :total, cells: [ nil, nil, nil, "Totals", legs.sum(BigDecimal("0"), &:debit), legs.sum(BigDecimal("0"), &:credit) ]) ],
                columns: [ Table::Column.new(label: "Date", type: :text), Table::Column.new(label: "Source", type: :text),
                           Table::Column.new(label: "Description", type: :text, source: :record), Table::Column.new(label: "Account", type: :text),
                           Table::Column.new(label: "Debit", type: :money), Table::Column.new(label: "Credit", type: :money) ])
    end

    private

    def all_entries
      @all_entries ||= begin
        mine  = Plutus::Amount.joins(:account).where(plutus_accounts: { tenant_id: organization.id }).select(:entry_id)
        scope = Plutus::Entry.where(id: mine).includes(debit_amounts: :account, credit_amounts: :account)
        scope = scope.where(date: period.from..) if period.from
        scope = scope.where(date: ..period.to)   if period.to
        found = scope.order(:date, :id).to_a
        load_documents(found)
        found.map do |entry|
          legs = entry.debit_amounts.map { |a| Leg.new(account: a.account, debit: a.amount, credit: BigDecimal("0")) } +
                 entry.credit_amounts.map { |a| Leg.new(account: a.account, debit: BigDecimal("0"), credit: a.amount) }
          Entry.new(number: entry.id, date: entry.date, source: EntrySource.label_for(entry.commercial_document), description: entry.description,
                    record: entry.commercial_document, legs: legs)
        end
      end
    end
  end
end
