module Reports
  # Invoices or bills dated in a period, as a list: one row a document
  # (Xero's Receivable / Payable Invoice Summary) or, with `detail:`, one row a
  # line. Drafts and voided documents are listed under their status but left
  # out of the totals. `status:` keeps one of STATUSES; the options' contact
  # keeps one contact's.
  class DocumentRegister < BaseReport
    STATUSES = { "draft" => "Draft", "awaiting" => "Awaiting payment", "paid" => "Paid", "voided" => "Voided" }.freeze
    KINDS    = { invoice: "Invoice", bill: "Bill" }.freeze

    def self.offers = %i[decimals]

    def initialize(organization:, kind:, options:, detail: false, status: nil)
      super(organization: organization, options: options)
      @kind   = KINDS.key?(kind.to_sym) ? kind.to_sym : :invoice
      @detail = detail
      @status = status.to_s if STATUSES.key?(status.to_s)
    end
    attr_reader :kind, :detail, :status

    def title    = "#{KINDS[kind]} #{detail ? 'detail' : 'summary'}"
    def subtitle = [ (STATUSES[status] if status), super ].compact.join(" · ")

    def documents
      @documents ||= begin
        scope = organization.documents.where(documentable_type: KINDS[kind]).includes(:contact, :payments, :documentable)
        scope = scope.includes(line_items: [ :account, :tax_rate, { tracking_selections: :tracking_option } ]) if detail
        scope = scope.where(date: period.from..) if period.from
        scope = scope.where(date: ..period.to)   if period.to
        scope = scope.where(contact_id: options.contact_id) if options.contact_id
        scope.order(:date, :id).select { |doc| status.nil? || status_of(doc) == status }
      end
    end

    def to_table = detail ? detail_table : summary_table

    private

    def status_of(doc)
      return "voided" if doc.voided?
      return "draft"  if doc.draft?
      doc.paid? ? "paid" : "awaiting"
    end

    def counted = documents.reject { |doc| doc.voided? || doc.draft? }
    def due_of(doc) = kind == :invoice ? doc.invoice.due_date : doc.bill.due_date

    def summary_table
      rows = documents.map do |doc|
        Table::Row.new(kind: :row, record: doc, cells: [ doc.label, doc.counterparty, doc.date, due_of(doc), doc.reference.presence, STATUSES[status_of(doc)],
                                                         doc.total, doc.paid_amount, doc.voided? ? BigDecimal("0") : doc.total - doc.paid_amount ])
      end
      sums = [ counted.sum(BigDecimal("0"), &:total), counted.sum(BigDecimal("0"), &:paid_amount) ]
      Table.new(title: title, subtitle: subtitle, rows: rows + [ Table::Row.new(kind: :total, cells: [ "Totals", nil, nil, nil, nil, nil, *sums, sums.first - sums.last ]) ],
                columns: [ Table::Column.new(label: KINDS[kind], type: :text, source: :record) ] +
                         %w[Contact Date Due Reference Status].map { |l| Table::Column.new(label: l, type: :text) } +
                         %w[Total Paid Outstanding].map { |l| Table::Column.new(label: l, type: :money) })
    end

    def detail_table
      rows = documents.flat_map do |doc|
        doc.line_items.map do |item|
          quantity = item.quantity.to_d
          Table::Row.new(kind: :row, record: doc, cells: [ doc.label, doc.counterparty, doc.date, item.description, (quantity.frac.zero? ? quantity.to_i : quantity.to_f).to_s, item.unit_amount,
                                                           [ item.account.code, item.account.name ].compact_blank.join(" "), item.tax_rate&.name,
                                                           item.tracking_selections.map { |s| s.tracking_option.name }.join(", ").presence, item.tax_total, item.gross ])
        end
      end
      lines = counted.flat_map(&:line_items)
      Table.new(title: title, subtitle: subtitle,
                rows: rows + [ Table::Row.new(kind: :total, cells: [ "Totals" ] + Array.new(8) + [ lines.sum(BigDecimal("0"), &:tax_total), lines.sum(BigDecimal("0"), &:gross) ]) ],
                columns: [ Table::Column.new(label: KINDS[kind], type: :text, source: :record) ] +
                         %w[Contact Date Description Quantity].map { |l| Table::Column.new(label: l, type: :text) } + [ Table::Column.new(label: "Unit price", type: :money) ] +
                         [ "Account", "Tax rate", "Tracking" ].map { |l| Table::Column.new(label: l, type: :text) } +
                         %w[Tax Amount].map { |l| Table::Column.new(label: l, type: :money) })
    end
  end
end
