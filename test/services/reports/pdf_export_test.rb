require "test_helper"

class Reports::PdfExportTest < ActiveSupport::TestCase
  T = Reports::Table

  def table(money_columns: 1)
    T.new(title: "Profit and loss", subtitle: "Mar 2026",
          columns: [ T::Column.new(label: "Code", type: :text), T::Column.new(label: "Account", type: :text),
                     *Array.new(money_columns) { |i| T::Column.new(label: "Col #{i}", type: :money) }, T::Column.new(label: "%", type: :percent) ],
          rows: [ T::Row.new(kind: :section,  cells: [ nil, "Revenue", *Array.new(money_columns), nil ]),
                  T::Row.new(kind: :row,      cells: [ "200", "Sales", *Array.new(money_columns, BigDecimal("1234.5")), BigDecimal("100") ]),
                  T::Row.new(kind: :row,      cells: [ nil, "As of", Date.new(2026, 3, 31), *Array.new(money_columns - 1), nil ]),
                  T::Row.new(kind: :total,    cells: [ nil, "Net income", *Array.new(money_columns, BigDecimal("-34.3")), nil ]) ])
  end

  def export(**how) = Reports::PdfExport.new(table(**how.slice(:money_columns)), organization_name: "Example Co", **how.except(:money_columns))

  test "it renders a PDF named for the report and its dates" do
    pdf = export
    assert pdf.render.start_with?("%PDF-")
    assert_equal "profit-and-loss-mar-2026.pdf", pdf.filename
  end

  test "cells read the way the page shows them" do
    assert_equal [ %w[Code Account Col\ 0 %], [ "", "Revenue", "", "" ], [ "200", "Sales", "$1,234.50", "100.0%" ],
                   [ "", "As of", "Mar 31, 2026", "" ], [ "", "Net income", "-$34.30", "" ] ], export.rows
    assert_equal "$1,235", export(decimals: false).rows[2][2]
  end

  test "a wide report turns the page on its side" do
    assert_equal :portrait,  export(money_columns: 3).layout
    assert_equal :landscape, export(money_columns: 9).layout
    assert export(money_columns: 13).render.start_with?("%PDF-")
  end
end
