module Reports
  # What happened between us and each customer (side: :receivable) or each
  # vendor (:payable) over a period: what was owed when it opened, every
  # invoice or bill and every payment in date order with a running balance,
  # and what is owed at the end, which is what the aging report says for that
  # date. Customer statements are drawn from it.
  class ContactActivity < BaseReport
    SIDES = { receivable: [ "Invoice", "Customer invoice activity" ], payable: [ "Bill", "Supplier bill activity" ] }.freeze

    Line  = Struct.new(:date, :kind, :label, :reference, :amount, :balance, :record, keyword_init: true)
    Block = Struct.new(:name, :contact, :opening, :lines, :closing, keyword_init: true)

    def self.offers = %i[decimals]

    def initialize(organization:, side:, options:)
      super(organization: organization, options: options)
      @side = SIDES.key?(side.to_sym) ? side.to_sym : :receivable
    end
    attr_reader :side

    def title = SIDES[side].last

    # A block for every contact that owed something at the start or had anything happen since.
    def blocks
      @blocks ||= documents.group_by(&:counterparty).filter_map { |name, docs| block_for(name, docs) }.sort_by { |b| b.name.to_s.downcase }
    end

    def to_table
      rows = blocks.flat_map do |block|
        [ Table::Row.new(kind: :section, cells: [ block.name ] + Array.new(5)),
          Table::Row.new(kind: :note, cells: [ nil, nil, "Opening balance", nil, nil, block.opening ]),
          *block.lines.map { |l| Table::Row.new(kind: :row, record: l.record, cells: [ l.date, l.kind, l.label, l.reference, l.amount, l.balance ]) },
          Table::Row.new(kind: :subtotal, cells: [ nil, nil, "Closing balance", nil, nil, block.closing ]) ]
      end
      Table.new(title: title, subtitle: subtitle,
                rows: rows + [ Table::Row.new(kind: :total, cells: [ nil, nil, "Total owing", nil, nil, blocks.sum(BigDecimal("0"), &:closing) ]) ],
                columns: [ Table::Column.new(label: "Date", type: :text), Table::Column.new(label: "Type", type: :text),
                           Table::Column.new(label: "Transaction", type: :text, source: :record), Table::Column.new(label: "Reference", type: :text),
                           Table::Column.new(label: "Amount", type: :money), Table::Column.new(label: "Balance", type: :money) ])
    end

    private

    def documents
      scope = organization.documents.posted.where(documentable_type: SIDES[side].first).includes(:contact, :payments, :documentable)
      scope = scope.where(date: ..period.to) if period.to
      scope = scope.where(contact_id: options.contact_id) if options.contact_id
      scope.order(:date, :id).to_a
    end

    def block_for(name, docs)
      start    = period.from
      earlier  = ->(date) { start && date < start }
      payments = docs.flat_map(&:payments).select { |p| period.to.nil? || p.paid_on <= period.to }
      opening  = docs.select { |d| earlier.(d.date) }.sum(BigDecimal("0"), &:total) - payments.select { |p| earlier.(p.paid_on) }.sum(BigDecimal("0"), &:amount)
      events   = docs.reject { |d| earlier.(d.date) }.map { |d| [ d.date, 0, d.id, SIDES[side].first, d.label, d.reference.presence, d.total, d ] } +
                 payments.reject { |p| earlier.(p.paid_on) }.map { |p| [ p.paid_on, 1, p.id, "Payment", "Payment · #{p.document.label}", p.document.reference.presence, -p.amount, p ] }
      return if events.empty? && opening.zero?
      running = opening
      lines = events.sort_by { |e| e.first(3) }.map do |date, _, _, kind, label, reference, amount, record|
        Line.new(date: date, kind: kind, label: label, reference: reference, amount: amount, balance: running += amount, record: record)
      end
      Block.new(name: name, contact: docs.first.contact, opening: opening, lines: lines, closing: running)
    end
  end
end
