module Reports
  class AccountsReceivableAging < BaseReport
    BUCKETS = [ "Current", "1-30", "31-60", "61-90", "90+" ].freeze

    Row = Struct.new(:contact_name, :buckets, :total, keyword_init: true)

    def self.as_of? = true

    def initialize(organization:, as_of: Date.current, options: nil)
      super(organization: organization, from: nil, to: as_of, options: options)
    end

    def as_of    = to
    def title    = "Receivables aging"
    def subtitle = "As of #{as_of.strftime('%b %-d, %Y')}"

    def to_table
      Table.new(title: title, subtitle: subtitle,
                columns: [ Table::Column.new(label: "Customer", type: :text), *BUCKETS.map { |b| Table::Column.new(label: b, type: :money) },
                           Table::Column.new(label: "Total", type: :money) ],
                rows: rows.map { |r| Table::Row.new(kind: :row, cells: [ r.contact_name, *BUCKETS.map { |b| r.buckets[b].zero? ? nil : r.buckets[b] }, r.total ]) } +
                      [ Table::Row.new(kind: :total, cells: [ "Totals", *BUCKETS.map { |b| totals_by_bucket[b] }, grand_total ]) ])
    end

    def rows
      @rows ||= outstanding_invoices
        .group_by { |inv| inv.counterparty }
        .map { |name, invs| build_row(name, invs) }
        .sort_by { |r| -r.total }
    end

    def totals_by_bucket
      @totals_by_bucket ||= BUCKETS.index_with do |b|
        rows.sum { |r| r.buckets[b] || BigDecimal("0") }
      end
    end

    def grand_total = rows.sum(&:total)

    private

    def outstanding_invoices
      organization.documents.posted.invoices.includes(:contact, :payments, :documentable)
                  .select { |inv| inv.balance_due.positive? }
    end

    def build_row(name, invs)
      buckets = Hash.new(BigDecimal("0"))
      total   = BigDecimal("0")
      invs.each do |inv|
        b = bucket_for(inv.invoice.due_date)
        buckets[b] += inv.balance_due
        total     += inv.balance_due
      end
      Row.new(contact_name: name, buckets: buckets, total: total)
    end

    def bucket_for(due_date)
      days = (as_of - due_date).to_i
      return "Current" if days <= 0
      return "1-30"    if days <= 30
      return "31-60"   if days <= 60
      return "61-90"   if days <= 90
      "90+"
    end
  end
end
