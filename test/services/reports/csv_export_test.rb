require "test_helper"
require "csv"

class Reports::CsvExportTest < ActiveSupport::TestCase
  T = Reports::Table

  setup do
    @table = T.new(
      title: "Profit and loss", subtitle: "Mar 2026",
      columns: [ T::Column.new(label: "Code", type: :text), T::Column.new(label: "Account", type: :text),
                 T::Column.new(label: "Mar 2026", type: :money), T::Column.new(label: "%", type: :percent) ],
      rows: [ T::Row.new(kind: :section,  cells: [ nil, "Revenue", nil, nil ]),
              T::Row.new(kind: :row,      cells: [ "200", "Sales, \"net\"", BigDecimal("1234.5"), BigDecimal("100") ]),
              T::Row.new(kind: :subtotal, cells: [ nil, "Total revenue", BigDecimal("1234.5"), BigDecimal("100") ]),
              T::Row.new(kind: :row,      cells: [ "400", "Hosting", BigDecimal("-0.1") + BigDecimal("0.3"), BigDecimal("16.2049") ]),
              T::Row.new(kind: :row,      cells: [ nil, "As of", Date.new(2026, 3, 31), nil ]),
              T::Row.new(kind: :total,    cells: [ nil, "Net income", BigDecimal("-1034.30"), nil ]) ])
    @rows = CSV.parse(Reports::CsvExport.new(@table).to_csv)
  end

  test "the first row is the column headings" do
    assert_equal [ "Code", "Account", "Mar 2026", "%" ], @rows.first
  end

  test "sections, rows and totals each get a row, in order" do
    assert_equal [ "Revenue", "Sales, \"net\"", "Total revenue", "Hosting", "As of", "Net income" ], @rows.drop(1).map { |r| r[1] }
    assert_equal 7, @rows.size
  end

  test "amounts are plain decimals: no currency sign, no thousands separator, two places" do
    assert_equal "1234.50", @rows[2][2]
    assert_equal "0.20", @rows[4][2]
    assert_equal "-1034.30", @rows[6][2]
  end

  test "percentages have one decimal place and no sign" do
    assert_equal "100.0", @rows[2][3]
    assert_equal "16.2", @rows[4][3]
  end

  test "blanks stay blank and dates are ISO" do
    assert_equal [ nil, "Revenue", nil, nil ], @rows[1]
    assert_equal "2026-03-31", @rows[5][2]
  end

  test "text that a spreadsheet would run as a formula is defused" do
    table = T.new(title: "t", columns: [ T::Column.new(label: "Account", type: :text) ],
                  rows: [ T::Row.new(kind: :row, cells: [ "=HYPERLINK(\"http://example.test\")" ]), T::Row.new(kind: :row, cells: [ "-Refunds" ]) ])
    rows = CSV.parse(Reports::CsvExport.new(table).to_csv)
    assert_equal "'=HYPERLINK(\"http://example.test\")", rows[1][0]
    assert_equal "'-Refunds", rows[2][0]
  end

  test "the file is named for the report and its dates" do
    assert_equal "profit-and-loss-mar-2026.csv", Reports::CsvExport.new(@table).filename
  end

  test "a column heading that a spreadsheet would run as a formula is defused, as a cell is" do
    table = T.new(title: "t", subtitle: "s", columns: [ T::Column.text("Account"), T::Column.money('=HYPERLINK("https://x.example","Open")') ], rows: [])
    assert_equal [ "Account", %('=HYPERLINK("https://x.example","Open")) ], CSV.parse(Reports::CsvExport.new(table).to_csv).first
  end
end
