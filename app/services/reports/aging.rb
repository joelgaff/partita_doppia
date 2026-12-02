module Reports
  # What both aging reports share: who owes what as at a date, in buckets of
  # days past due. A report including it says which documents it ages
  # (`aging_documents`), when each is due (`due_date_of`) and what it calls
  # them (`party_label`, `document_label`).
  #
  # `detail:` lists every outstanding document under its contact; `age_by:
  # "date"` ages from the document's own date instead of its due date; `days:`
  # is how wide a bucket is (7, 14, 30 or 60). Outstanding is as at the date:
  # documents dated later and payments made later are left out.
  module Aging
    WIDTHS  = [ 7, 14, 30, 60 ].freeze
    BUCKETS = [ "Current", "1-30", "31-60", "61-90", "90+" ].freeze

    Row   = Struct.new(:contact_name, :buckets, :total, :entries, keyword_init: true)
    Entry = Struct.new(:document, :contact_name, :date, :due_date, :total, :paid, :due, :bucket, keyword_init: true)

    def self.included(base)
      base.extend(ClassMethods)
    end

    module ClassMethods
      def as_of? = true
      def defaults = { preset: nil }
    end

    def initialize(organization:, as_of: Date.current, options: nil, detail: false, age_by: nil, days: nil)
      super(organization: organization, from: nil, to: as_of, options: options)
      @detail = detail
      @age_by = age_by.to_s == "date" ? "date" : "due_date"
      @days   = WIDTHS.include?(days.to_i) ? days.to_i : 30
    end

    attr_reader :detail, :age_by, :days

    def as_of    = to
    def subtitle = "As of #{as_of.strftime('%b %-d, %Y')}#{' · by ' + document_label.downcase + ' date' if age_by == 'date'}"

    def buckets = [ "Current", "1-#{days}", "#{days + 1}-#{days * 2}", "#{days * 2 + 1}-#{days * 3}", "#{days * 3}+" ]

    # Every document with something still owing at the date, with its bucket.
    def entries
      @entries ||= aging_documents.where(date: ..as_of).includes(:contact, :payments, :documentable).filter_map do |doc|
        paid = doc.payments.select { |p| p.paid_on <= as_of }.sum(BigDecimal("0"), &:amount)
        next unless doc.total > paid
        due = due_date_of(doc)
        Entry.new(document: doc, contact_name: doc.counterparty, date: doc.date, due_date: due, total: doc.total, paid: paid,
                  due: doc.total - paid, bucket: bucket_for(age_by == "date" ? doc.date : due))
      end
    end

    def rows
      @rows ||= entries.group_by(&:contact_name).map { |name, mine|
        sums = Hash.new(BigDecimal("0"))
        mine.each { |entry| sums[entry.bucket] += entry.due }
        Row.new(contact_name: name, buckets: sums, total: mine.sum(&:due), entries: mine.sort_by { |e| [ e.date, e.document.id ] })
      }.sort_by { |row| -row.total }
    end

    def totals_by_bucket = @totals_by_bucket ||= buckets.index_with { |b| rows.sum(BigDecimal("0")) { |r| r.buckets[b] } }
    def grand_total      = rows.sum(BigDecimal("0"), &:total)

    def to_table = detail ? detail_table : summary_table

    private

    def bucket_for(date)
      past = (as_of - date).to_i
      return buckets[0] if past <= 0
      buckets[[ (past - 1) / days + 1, 4 ].min]
    end

    def summary_table
      Table.new(title: title, subtitle: subtitle,
                columns: [ Table::Column.new(label: party_label, type: :text), *buckets.map { |b| Table::Column.new(label: b, type: :money) },
                           Table::Column.new(label: "Total", type: :money) ],
                rows: rows.map { |r| Table::Row.new(kind: :row, cells: [ r.contact_name, *buckets.map { |b| r.buckets[b].zero? ? nil : r.buckets[b] }, r.total ]) } +
                      [ Table::Row.new(kind: :total, cells: [ "Totals", *buckets.map { |b| totals_by_bucket[b] }, grand_total ]) ])
    end

    def detail_table
      body = rows.flat_map do |row|
        [ Table::Row.new(kind: :section, cells: [ row.contact_name ] + Array.new(7)),
          *row.entries.map { |e|
            Table::Row.new(kind: :row, record: e.document, cells: [ e.document.label, e.date, e.due_date, e.document.reference.presence, e.total, e.paid, e.due, e.bucket ])
          },
          Table::Row.new(kind: :subtotal, cells: [ "Total #{row.contact_name}", nil, nil, nil, row.entries.sum(&:total), row.entries.sum(&:paid), row.total, nil ]) ]
      end
      Table.new(title: "#{title}, detail", subtitle: subtitle,
                columns: [ Table::Column.new(label: document_label, type: :text, source: :record), Table::Column.new(label: "Date", type: :text),
                           Table::Column.new(label: "Due", type: :text), Table::Column.new(label: "Reference", type: :text),
                           Table::Column.new(label: "Total", type: :money), Table::Column.new(label: "Paid", type: :money),
                           Table::Column.new(label: "Outstanding", type: :money), Table::Column.new(label: "Age", type: :text) ],
                rows: body + [ Table::Row.new(kind: :total, cells: [ "Totals", nil, nil, nil, entries.sum(BigDecimal("0"), &:total), entries.sum(BigDecimal("0"), &:paid), grand_total, nil ]) ])
    end
  end
end
