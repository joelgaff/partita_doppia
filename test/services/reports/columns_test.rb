require "test_helper"

class Reports::ColumnsTest < ActiveSupport::TestCase
  TODAY = Date.new(2026, 5, 14)

  def columns(params = {}, how = {})
    options = Reports::Options.from_params(params, today: TODAY, fiscal_year_end_month: how[:fiscal_year_end_month] || 12)
    Reports::Columns.build(options, as_of: how[:as_of] || false)
  end

  def summary(cols) = cols.map { |c| [ c.kind, c.label ] }

  test "one period, one column" do
    cols = columns(preset: "last_month")
    assert_equal [ [ :period, "Apr 2026" ] ], summary(cols)
    assert_equal Reports::Period.new(from: Date.new(2026, 4, 1), to: Date.new(2026, 4, 30)), cols.first.period
    assert_equal "p0", cols.first.key
  end

  test "comparing adds the periods before, nearest first" do
    cols = columns(preset: "last_month", compare_count: "3")
    assert_equal [ "Apr 2026", "Mar 2026", "Feb 2026", "Jan 2026" ], cols.map(&:label)
    assert_equal %w[p0 p1 p2 p3], cols.map(&:key)
  end

  test "comparing with one period adds a variance column: this one less that one" do
    cols = columns(preset: "last_month", compare_count: "1", compare_unit: "year")
    assert_equal [ [ :period, "Apr 2026" ], [ :period, "Apr 2025" ], [ :variance, "Variance" ] ], summary(cols)
    assert_equal cols.first(2), cols.last.of
  end

  test "comparing with several periods has no variance column" do
    assert_not_includes columns(preset: "last_month", compare_count: "2").map(&:kind), :variance
  end

  test "splitting turns the range into a column a month, oldest first" do
    cols = columns(from: "2026-01-01", to: "2026-03-31", split: "month")
    assert_equal [ "Jan 2026", "Feb 2026", "Mar 2026" ], cols.map(&:label)
  end

  test "a split range ignores compare" do
    cols = columns(from: "2026-01-01", to: "2026-03-31", split: "month", compare_count: "2")
    assert_equal 3, cols.size
  end

  test "a total belongs to a split range, not to a comparison: adding this year to last means nothing" do
    assert_not_includes columns(preset: "last_month", compare_count: "2", total: "1").map(&:kind), :total
  end

  test "a total column sums the period columns, and needs more than one" do
    cols = columns(from: "2026-01-01", to: "2026-03-31", split: "month", total: "1")
    assert_equal [ :total, "Total" ], summary(cols).last
    assert_equal cols.first(3), cols.last.of
    assert_equal [ :period ], columns(preset: "last_month", total: "1").map(&:kind)
  end

  test "a year to date column runs from the start of the financial year to the period's end" do
    cols = columns({ preset: "last_month", ytd: "1" }, fiscal_year_end_month: 6)
    assert_equal [ :period, "YTD" ], summary(cols).last
    assert_equal Reports::Period.new(from: Date.new(2025, 7, 1), to: Date.new(2026, 4, 30)), cols.last.period
  end

  test "percent of income puts a column beside each period" do
    cols = columns(preset: "last_month", compare_count: "1", percent_of_income: "1")
    assert_equal [ [ :period, "Apr 2026" ], [ :percent, "%" ], [ :period, "Mar 2026" ], [ :percent, "%" ], [ :variance, "Variance" ] ], summary(cols)
    assert_equal [ cols[0] ], cols[1].of
  end

  test "a point-in-time report has a column per date, and no total or year to date" do
    cols = columns({ as_of: "2026-03-31", compare_count: "2", compare_unit: "quarter", total: "1", ytd: "1" }, as_of: true)
    assert_equal [ "Mar 31, 2026", "Dec 31, 2025", "Sep 30, 2025" ], cols.map(&:label)
    assert cols.all? { |c| c.period.from.nil? }
  end

  test "a point-in-time report never splits" do
    assert_equal 1, columns({ as_of: "2026-03-31", split: "month" }, as_of: true).size
  end

  test "period columns are the ones that hold their own figures" do
    cols = columns(preset: "last_month", compare_count: "1", percent_of_income: "1")
    assert_equal [ "Apr 2026", "Mar 2026" ], cols.select(&:period?).map(&:label)
    assert cols.last.derived?
  end
end
