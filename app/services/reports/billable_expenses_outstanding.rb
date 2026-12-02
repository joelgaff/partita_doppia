module Reports
  # Costs flagged to be billed to a customer that no invoice, draft included,
  # has picked up yet, by customer. As things stand now: it takes no dates.
  class BillableExpensesOutstanding < BaseReport
    Customer = Struct.new(:contact, :documents, :total, keyword_init: true)

    def self.as_of? = true
    def self.defaults = { preset: nil }

    def title    = "Billable expenses outstanding"
    def subtitle = "As of #{Date.current.strftime('%b %-d, %Y')}"
    def columns  = []

    def customers
      @customers ||= organization.documents.posted.unbilled.where.not(billable_to_id: nil).includes(:contact, :billable_to, :documentable).order(:date, :id)
                                 .group_by(&:billable_to).map { |contact, docs| Customer.new(contact: contact, documents: docs, total: docs.sum(&:total)) }
                                 .sort_by { |c| c.contact.name.downcase }
    end

    def to_table
      rows = customers.flat_map do |customer|
        [ Table::Row.new(kind: :section, cells: [ customer.contact.name, nil, nil, nil ]),
          *customer.documents.map { |d| Table::Row.new(kind: :row, record: d, cells: [ d.date, d.counterparty, d.label, d.total ]) },
          Table::Row.new(kind: :subtotal, cells: [ nil, nil, "Total #{customer.contact.name}", customer.total ]) ]
      end
      rows = [ Table::Row.new(kind: :note, cells: [ nil, nil, "Every billable cost is on an invoice.", nil ]) ] if rows.empty?
      Table.new(title: title, subtitle: subtitle,
                rows: rows + (customers.any? ? [ Table::Row.new(kind: :total, cells: [ nil, nil, "Total to bill", customers.sum(&:total) ]) ] : []),
                columns: [ Table::Column.new(label: "Date", type: :text), Table::Column.new(label: "Vendor", type: :text),
                           Table::Column.new(label: "Cost", type: :text, source: :record), Table::Column.new(label: "Amount", type: :money) ])
    end
  end
end
