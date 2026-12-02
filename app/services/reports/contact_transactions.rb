module Reports
  # Everything with one contact in a period: their invoices, bills, expenses
  # and deposits, and the payments on their invoices and bills, each kind
  # under its own heading with a total.
  class ContactTransactions < BaseReport
    KINDS = { "Invoice" => "Invoices", "Bill" => "Bills", "Expense" => "Expenses", "Deposit" => "Deposits" }.freeze

    def initialize(organization:, contact:, options:)
      super(organization: organization, options: options)
      @contact = contact
    end
    attr_reader :contact

    def title    = "Contact transactions"
    def subtitle = "#{contact.name} · #{super}"

    def to_table
      groups = KINDS.map { |type, heading| [ heading, documents.select { |d| d.documentable_type == type }.map { |d| [ d.date, d.label, d.reference.presence, d.total, d ] } ] } +
               [ [ "Payments received", payments(:received) ], [ "Payments made", payments(:made) ] ]
      rows = groups.reject { |_, items| items.empty? }.flat_map do |heading, items|
        [ Table::Row.new(kind: :section, cells: [ heading, nil, nil, nil ]),
          *items.sort_by { |i| [ i.first, i.last.id ] }.map { |date, label, reference, amount, record| Table::Row.new(kind: :row, record: record, cells: [ date, label, reference, amount ]) },
          Table::Row.new(kind: :subtotal, cells: [ nil, "Total #{heading.downcase}", nil, items.sum(BigDecimal("0")) { |i| i[3] } ]) ]
      end
      rows = [ Table::Row.new(kind: :note, cells: [ nil, "Nothing with #{contact.name} in these dates.", nil, nil ]) ] if rows.empty?
      Table.new(title: title, subtitle: subtitle, rows: rows,
                columns: [ Table::Column.new(label: "Date", type: :text), Table::Column.new(label: "Transaction", type: :text, source: :record),
                           Table::Column.new(label: "Reference", type: :text), Table::Column.new(label: "Amount", type: :money) ])
    end

    private

    def in_period(scope, column)
      scope = scope.where(column => period.from..) if period.from
      scope = scope.where(column => ..period.to)   if period.to
      scope
    end

    def documents = @documents ||= in_period(organization.documents.posted.where(contact_id: contact.id, documentable_type: KINDS.keys), :date).includes(:documentable).order(:date, :id).to_a

    def payments(direction)
      type = direction == :received ? "Invoice" : "Bill"
      mine = organization.documents.posted.where(contact_id: contact.id, documentable_type: type)
      in_period(Payment.where(document_id: mine.select(:id)), :paid_on).includes(document: :documentable)
        .map { |p| [ p.paid_on, "Payment · #{p.document.label}", p.document.reference.presence, p.amount, p ] }
    end
  end
end
