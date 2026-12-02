require "test_helper"

class Reports::TableSectionsTest < ActiveSupport::TestCase
  T = Reports::Table

  setup do
    row = ->(kind, label) { T::Row.new(kind: kind, cells: [ label, nil ]) }
    @table = T.new(title: "P", subtitle: "s", columns: [ T::Column.new(label: "Account", type: :text), T::Column.new(label: "x", type: :money) ],
                   rows: [ row.(:section, "Revenue"), row.(:row, "Sales"), row.(:subtotal, "Total revenue"),
                           row.(:section, "Expenses"), row.(:row, "Hosting"), row.(:subtotal, "Total expenses"),
                           row.(:total, "Net income") ])
  end

  def labels(table) = table.rows.map { |r| r.cells.first }

  test "a table lists its sections" do
    assert_equal %w[Revenue Expenses], @table.sections
  end

  test "hiding a section drops its heading, rows and subtotal, and leaves the grand total" do
    assert_equal [ "Revenue", "Sales", "Total revenue", "Net income" ], labels(@table.without_sections([ "Expenses" ]))
    assert_equal [ "Net income" ], labels(@table.without_sections(%w[Revenue Expenses]))
  end

  test "hiding nothing, or a section it doesn't have, changes nothing; the original is never touched" do
    assert_equal labels(@table), labels(@table.without_sections([]))
    assert_equal labels(@table), labels(@table.without_sections([ "Assets" ]))
    @table.without_sections([ "Revenue" ])
    assert_equal 7, @table.rows.size
  end

  test "a table can be retitled" do
    assert_equal "Board pack", @table.titled("Board pack").title
    assert_equal "P", @table.title
    assert_equal "board-pack-s.csv", @table.titled("Board pack").filename("csv")
  end

  test "a section row is its label and blanks across the table, in the column asked for" do
    assert_equal [ "Assets", nil, nil ], T::Row.section("Assets", width: 3).cells
    assert_equal [ nil, "Summary", nil, nil ], T::Row.section("Summary", width: 4, at: 1).cells
    assert_equal [ :section, [ "x", 1 ] ], T::Row.section(cells: [ "x", 1 ]).then { |r| [ r.kind, r.cells ] }
  end
end
