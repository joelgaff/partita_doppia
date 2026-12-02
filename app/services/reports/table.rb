module Reports
  # A report laid out as rows of cells, the one shape the page, the CSV and the
  # PDF are all drawn from. Cells line up with the columns; a cell is text, a
  # BigDecimal, a Date or nil.
  Table = Struct.new(:title, :subtitle, :columns, :rows, keyword_init: true) do
    def filename(extension) = "#{[ title, subtitle ].compact.join(' ').parameterize}.#{extension}"

    # The headings of its sections, in order.
    def sections = rows.select { |r| r.kind == :section }.filter_map { |r| r.cells.compact.first }

    # A copy under another title.
    def titled(title) = self.class.new(**to_h, title: title)

    # A copy without the named sections: each goes from its heading to the row
    # before the next heading or grand total.
    def without_sections(names)
      hiding = false
      kept = rows.reject do |row|
        hiding = names.include?(row.cells.compact.first) if row.kind == :section
        hiding = false if row.kind == :total
        hiding
      end
      self.class.new(**to_h, rows: kept)
    end
  end

  class Table
    # `type` says how a cell reads (:text, :money, :percent); `source` is the
    # report column behind a money column, for the link to its transactions,
    # or :record on the text column that links to the row's record.
    Column = Struct.new(:label, :type, :source, keyword_init: true) do
      def self.text(label)                 = new(label: label, type: :text)
      def self.link(label)                 = new(label: label, type: :text, source: :record)   # opens the row's record
      def self.money(label, source: nil)   = new(label: label, type: :money, source: source)
      def self.percent(label, source: nil) = new(label: label, type: :percent, source: source)
    end

    # `kind` is :section (a heading), :row, :subtotal, :total or :note.
    # `account` is the account a row is about, when there is one; `record` is
    # the document or payment behind a row that is one transaction.
    Row = Struct.new(:kind, :cells, :account, :record, keyword_init: true) do
      # A heading: `section("Assets", width: 7)` is the label and blanks across the
      # table (`at:` puts it in another column); or pass the cells whole.
      def self.section(label = nil, width: nil, at: 0, **row)
        row[:cells] ||= Array.new(width).tap { |cells| cells[at] = label }
        new(kind: :section, **row)
      end
      def self.line(**row)     = new(kind: :row, **row)        # an ordinary row
      def self.subtotal(**row) = new(kind: :subtotal, **row)
      def self.total(**row)    = new(kind: :total, **row)
      def self.note(**row)     = new(kind: :note, **row)       # a quieter row: an opening balance, a remark
    end
  end
end
