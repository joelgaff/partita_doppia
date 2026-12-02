require "csv"

module Reports
  # A report table as CSV: a heading row, then every row as it stands, amounts
  # as plain decimals so a spreadsheet reads them as numbers.
  class CsvExport
    FORMULA_START = /\A[=+\-@\t\r]/

    def initialize(table)
      @table = table
    end

    def filename = @table.filename("csv")

    def to_csv
      CSV.generate do |csv|
        csv << @table.columns.map { |column| write(column.label, nil) }   # a heading can be a name someone typed (a tracking option)
        @table.rows.each { |row| csv << row.cells.each_with_index.map { |cell, i| write(cell, @table.columns[i]) } }
      end
    end

    private

    def write(cell, column)
      case cell
      when nil        then nil
      when Date       then cell.iso8601
      when BigDecimal, Float, Integer
        column&.type == :percent ? format("%.1f", cell.round(1)) : format("%.2f", cell.round(2))
      else cell.to_s.match?(FORMULA_START) ? "'#{cell}" : cell.to_s   # a spreadsheet would run it as a formula
      end
    end
  end
end
