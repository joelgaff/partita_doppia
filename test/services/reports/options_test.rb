require "test_helper"

class Reports::OptionsTest < ActiveSupport::TestCase
  TODAY = Date.new(2026, 5, 14)

  def options(params = {}, context = {})
    Reports::Options.from_params(ActionController::Parameters.new(params), today: TODAY, **context)
  end

  test "with nothing asked, a report covers the year to date, accrual, one column" do
    o = options
    assert_equal "year_to_date", o.preset
    assert_equal [ Date.new(2026, 1, 1), TODAY ], [ o.from, o.to ]
    assert_equal "accrual", o.basis
    assert_equal 0, o.compare_count
    assert_nil o.split
    assert o.show_codes
    assert o.decimals
    assert_not o.zero_rows
  end

  test "a preset sets the dates and wins over dates sent with it" do
    o = options(preset: "last_month", from: "2020-01-01", to: "2020-01-31")
    assert_equal [ Date.new(2026, 4, 1), Date.new(2026, 4, 30) ], [ o.from, o.to ]
    assert_equal "Last month", o.preset_name
  end

  test "a preset follows the organisation's financial year" do
    o = options({ preset: "this_financial_year" }, fiscal_year_end_month: 6)
    assert_equal [ Date.new(2025, 7, 1), Date.new(2026, 6, 30) ], [ o.from, o.to ]
  end

  test "dates on their own are a custom range" do
    o = options(from: "2026-02-01", to: "2026-02-28")
    assert_nil o.preset
    assert_equal [ Date.new(2026, 2, 1), Date.new(2026, 2, 28) ], [ o.from, o.to ]
    assert_equal Reports::Period.new(from: Date.new(2026, 2, 1), to: Date.new(2026, 2, 28)), o.period
  end

  test "one date on its own keeps the default for the other" do
    assert_equal [ Date.new(2026, 1, 1), Date.new(2026, 3, 31) ], options(to: "2026-03-31").then { |o| [ o.from, o.to ] }
    assert_equal [ Date.new(2026, 3, 1), TODAY ], options(from: "2026-03-01").then { |o| [ o.from, o.to ] }
  end

  test "as_of is another name for the end date" do
    o = options(as_of: "2026-03-31")
    assert_equal Date.new(2026, 3, 31), o.to
    assert_equal Date.new(2026, 3, 31), o.as_of
  end

  test "nonsense falls back to the defaults" do
    o = options(from: "soon", to: "2026-13-45", preset: "next_decade", compare_count: "99", compare_unit: "fortnight",
                split: "hour", basis: "vibes")
    assert_equal [ Date.new(2026, 1, 1), TODAY ], [ o.from, o.to ]
    assert_equal 11, o.compare_count
    assert_equal "month", o.compare_unit
    assert_nil o.split
    assert_equal "accrual", o.basis
    assert_equal 0, options(compare_count: "-3").compare_count
  end

  test "a range the wrong way round is put right" do
    o = options(from: "2026-03-31", to: "2026-03-01")
    assert_equal [ Date.new(2026, 3, 1), Date.new(2026, 3, 31) ], [ o.from, o.to ]
  end

  test "filters are lists of ids, blanks dropped" do
    o = options(tracking_option_ids: [ "", "4", "9" ], account_ids: [ "12" ], contact_id: "7")
    assert_equal [ 4, 9 ], o.tracking_option_ids
    assert_equal [ 12 ], o.account_ids
    assert_equal 7, o.contact_id
    assert o.filtered_by_tracking?
    assert_not options.filtered_by_tracking?
  end

  test "a tracking filter can ask for lines with no option of a category" do
    o = options(tracking_option_ids: [ "4", "none:7", "none:x", "none:" ])
    assert_equal [ 4, "none:7" ], o.tracking_option_ids
    assert_equal [ "4", "none:7" ], o.to_query["tracking_option_ids"]
    assert_equal o, options(o.to_query)
    assert options(tracking_option_ids: [ "none:7" ]).filtered_by_tracking?
  end

  test "the query string carries only what differs from the defaults" do
    assert_equal({}, options.to_query)
    assert_equal({ "preset" => "last_month" }, options(preset: "last_month").to_query)
    assert_equal({ "from" => "2026-02-01", "to" => "2026-02-28" }, options(from: "2026-02-01", to: "2026-02-28").to_query)
    assert_equal({ "preset" => "this_month", "compare_count" => "3", "show_codes" => "0", "total" => "1",
                   "tracking_option_ids" => [ "4" ] },
                 options(preset: "this_month", compare_count: "3", show_codes: "0", total: "1", tracking_option_ids: [ "4" ]).to_query)
  end

  test "options survive a trip through the query string" do
    [ {},
      { preset: "last_quarter", compare_count: "2", compare_unit: "quarter", percent_of_income: "1" },
      { from: "2025-07-01", to: "2026-06-30", split: "month", total: "1", ytd: "1", zero_rows: "1", decimals: "0" },
      { as_of: "2026-03-31", account_ids: [ "3", "5" ], contact_id: "2", tracking_option_ids: [ "8" ] } ].each do |params|
      original = options(params)
      assert_equal original, options(original.to_query), params.inspect
    end
  end

  test "a saved preset moves with the calendar; saved dates don't" do
    saved = options(preset: "this_month").to_query
    later = Reports::Options.from_params(ActionController::Parameters.new(saved), today: Date.new(2026, 8, 3))
    assert_equal [ Date.new(2026, 8, 1), Date.new(2026, 8, 31) ], [ later.from, later.to ]
  end

  test "changing one setting keeps the rest" do
    o = options(preset: "last_month", compare_count: "2").merge(compare_count: 0, show_codes: false)
    assert_equal({ "preset" => "last_month", "show_codes" => "0" }, o.to_query)
    assert_equal Date.new(2026, 4, 1), o.from
  end

  test "a report can start from its own defaults" do
    o = options({}, defaults: { preset: "this_month" })
    assert_equal [ Date.new(2026, 5, 1), Date.new(2026, 5, 31) ], [ o.from, o.to ]
    assert_equal({}, o.to_query)
    assert_equal({ "preset" => "year_to_date" }, options({ preset: "year_to_date" }, defaults: { preset: "this_month" }).to_query)
  end

  test "a point-in-time report defaults to today with no start" do
    o = options({}, defaults: { preset: nil })
    assert_nil o.preset
    assert_equal TODAY, o.to
    assert_equal({}, o.to_query)
    assert_equal({ "to" => "2026-03-31" }, options({ as_of: "2026-03-31" }, defaults: { preset: nil }).to_query.slice("to", "from"))
  end
end
