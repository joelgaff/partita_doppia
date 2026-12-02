module Reports
  # A report laid out as rows of cells, the one shape the page, the CSV and the
  # PDF are all drawn from. Cells line up with the columns; a cell is text, a
  # BigDecimal, a Date or nil.
  Table = Struct.new(:title, :subtitle, :columns, :rows, keyword_init: true) do
    def filename(extension) = "#{[ title, subtitle ].compact.join(' ').parameterize}.#{extension}"
  end

  class Table
    # `type` says how a cell reads (:text, :money, :percent); `source` is the
    # report column behind a money column, for the link to its transactions.
    Column = Struct.new(:label, :type, :source, keyword_init: true)

    # `kind` is :section (a heading), :row, :subtotal, :total or :note.
    # `account` is the account a row is about, when there is one.
    Row = Struct.new(:kind, :cells, :account, keyword_init: true)
  end
end
