require "test_helper"

class Reports::PeriodTest < ActiveSupport::TestCase
  TODAY = Date.new(2026, 5, 14)

  def preset(name, **opts) = Reports::Period.preset(name, today: TODAY, **opts)
  def dates(period) = [ period.from, period.to ]

  test "this month and last month are whole calendar months" do
    assert_equal [ Date.new(2026, 5, 1), Date.new(2026, 5, 31) ], dates(preset(:this_month))
    assert_equal [ Date.new(2026, 4, 1), Date.new(2026, 4, 30) ], dates(preset(:last_month))
  end

  test "to-date presets stop today" do
    assert_equal [ Date.new(2026, 5, 1), TODAY ], dates(preset(:month_to_date))
    assert_equal [ Date.new(2026, 4, 1), TODAY ], dates(preset(:quarter_to_date))
    assert_equal [ Date.new(2026, 1, 1), TODAY ], dates(preset(:year_to_date))
  end

  test "quarters are calendar quarters when the year ends in December" do
    assert_equal [ Date.new(2026, 4, 1), Date.new(2026, 6, 30) ], dates(preset(:this_quarter))
    assert_equal [ Date.new(2026, 1, 1), Date.new(2026, 3, 31) ], dates(preset(:last_quarter))
  end

  test "the financial year defaults to the calendar year" do
    assert_equal [ Date.new(2026, 1, 1), Date.new(2026, 12, 31) ], dates(preset(:this_financial_year))
    assert_equal [ Date.new(2025, 1, 1), Date.new(2025, 12, 31) ], dates(preset(:last_financial_year))
  end

  test "a financial year ending in June starts in July, and quarters and year to date follow it" do
    june = { fiscal_year_end_month: 6 }
    assert_equal [ Date.new(2025, 7, 1), Date.new(2026, 6, 30) ], dates(preset(:this_financial_year, **june))
    assert_equal [ Date.new(2024, 7, 1), Date.new(2025, 6, 30) ], dates(preset(:last_financial_year, **june))
    assert_equal [ Date.new(2025, 7, 1), TODAY ],                 dates(preset(:year_to_date, **june))
    assert_equal [ Date.new(2026, 4, 1), Date.new(2026, 6, 30) ], dates(preset(:this_quarter, **june))

    august = { fiscal_year_end_month: 8 }   # quarters start in Sep, Dec, Mar, Jun
    assert_equal [ Date.new(2026, 3, 1), Date.new(2026, 5, 31) ], dates(preset(:this_quarter, **august))
    assert_equal [ Date.new(2025, 12, 1), Date.new(2026, 2, 28) ], dates(preset(:last_quarter, **august))
  end

  test "an unknown preset is nil" do
    assert_nil preset(:next_decade)
    assert_nil preset(nil)
  end

  test "every preset has a name to show" do
    Reports::Period::PRESETS.each_key { |name| assert preset(name), name.to_s }
    assert_equal "This financial year", Reports::Period::PRESETS[:this_financial_year]
  end

  test "previous months of a whole month are whole months, across a year boundary" do
    feb = Reports::Period.new(from: Date.new(2026, 2, 1), to: Date.new(2026, 2, 28))
    assert_equal [ [ Date.new(2026, 1, 1), Date.new(2026, 1, 31) ],
                   [ Date.new(2025, 12, 1), Date.new(2025, 12, 31) ],
                   [ Date.new(2025, 11, 1), Date.new(2025, 11, 30) ] ],
                 feb.previous(3, :month).map { |p| dates(p) }
  end

  test "previous periods of a part month keep the same days" do
    part = Reports::Period.new(from: Date.new(2026, 5, 1), to: Date.new(2026, 5, 14))
    assert_equal [ [ Date.new(2026, 4, 1), Date.new(2026, 4, 14) ] ], part.previous(1, :month).map { |p| dates(p) }
    assert_equal [ [ Date.new(2026, 2, 1), Date.new(2026, 2, 14) ] ], part.previous(1, :quarter).map { |p| dates(p) }
    assert_equal [ [ Date.new(2025, 5, 1), Date.new(2025, 5, 14) ] ], part.previous(1, :year).map { |p| dates(p) }
  end

  test "previous years of a leap February end on the month's last day" do
    feb = Reports::Period.new(from: Date.new(2024, 2, 1), to: Date.new(2024, 2, 29))
    assert_equal [ Date.new(2023, 2, 1), Date.new(2023, 2, 28) ], dates(feb.previous(1, :year).first)
  end

  test "splitting by month clips the first and last months to the range" do
    range = Reports::Period.new(from: Date.new(2025, 11, 18), to: Date.new(2026, 1, 10))
    assert_equal [ [ Date.new(2025, 11, 18), Date.new(2025, 11, 30) ],
                   [ Date.new(2025, 12, 1),  Date.new(2025, 12, 31) ],
                   [ Date.new(2026, 1, 1),   Date.new(2026, 1, 10) ] ],
                 range.split(:month).map { |p| dates(p) }
  end

  test "splitting by quarter and by year" do
    year = Reports::Period.new(from: Date.new(2025, 1, 1), to: Date.new(2026, 2, 15))
    assert_equal 5, year.split(:quarter).size
    assert_equal [ Date.new(2026, 1, 1), Date.new(2026, 2, 15) ], dates(year.split(:quarter).last)
    assert_equal [ [ Date.new(2025, 1, 1), Date.new(2025, 12, 31) ], [ Date.new(2026, 1, 1), Date.new(2026, 2, 15) ] ],
                 year.split(:year).map { |p| dates(p) }
  end

  test "labels: a whole month, a whole year, anything else" do
    assert_equal "Feb 2026", Reports::Period.new(from: Date.new(2026, 2, 1), to: Date.new(2026, 2, 28)).label
    assert_equal "2025",     Reports::Period.new(from: Date.new(2025, 1, 1), to: Date.new(2025, 12, 31)).label
    assert_equal "May 1 – May 14, 2026", Reports::Period.new(from: Date.new(2026, 5, 1), to: Date.new(2026, 5, 14)).label
    assert_equal "Nov 18, 2025 – Jan 10, 2026", Reports::Period.new(from: Date.new(2025, 11, 18), to: Date.new(2026, 1, 10)).label
    assert_equal "Closing",  Reports::Period.new(from: Date.new(2026, 5, 1), to: Date.new(2026, 5, 14), label: "Closing").label
  end

  test "an open start reads as up to the end date" do
    assert_equal "To Jun 30, 2026", Reports::Period.new(from: nil, to: Date.new(2026, 6, 30)).label
    assert_equal "From Jun 30, 2026", Reports::Period.new(from: Date.new(2026, 6, 30), to: nil).label
    assert_equal "All dates", Reports::Period.new(from: nil, to: nil).label
  end

  test "periods with the same dates are equal" do
    a = Reports::Period.new(from: Date.new(2026, 5, 1), to: Date.new(2026, 5, 14))
    assert_equal a, Reports::Period.new(from: Date.new(2026, 5, 1), to: Date.new(2026, 5, 14))
  end
end
