require "test_helper"

class SavedReportTest < ActiveSupport::TestCase
  setup do
    @org = organizations(:one)
    @sales = Plutus::Revenue.create!(tenant: @org, name: "Sales")
  end

  def save_report(**attrs)
    @org.saved_reports.create({ name: "Monthly P&L", report_type: "profit_and_loss", options: { "preset" => "last_month", "compare_count" => "3" } }.merge(attrs))
  end

  test "a saved report has a name, a kind of report and the settings it was saved with" do
    report = save_report
    assert report.persisted?, report.errors.full_messages.to_sentence
    assert_equal({ "preset" => "last_month", "compare_count" => "3" }, report.reload.options)
    assert_not report.favorite
    assert_equal [], report.hidden_sections
  end

  test "the name is needed and is one of a kind within the organisation" do
    assert_not save_report(name: " ").persisted?
    save_report
    again = save_report(name: "monthly p&l")
    assert_includes again.errors[:name].join, "taken"
    assert organizations(:two).saved_reports.create(name: "Monthly P&L", report_type: "profit_and_loss").persisted?
  end

  test "only the reports that exist can be saved" do
    assert_not save_report(report_type: "horoscope").persisted?
    SavedReport::TYPES.each_key { |type| assert save_report(name: type, report_type: type).persisted?, type }
  end

  test "settings are kept only in the form the report reads: unknown keys and nonsense are dropped" do
    report = save_report(options: { "preset" => "last_month", "compare_count" => "99", "split" => "hour", "show_codes" => "0",
                                    "admin" => "1", "tracking_option_ids" => [ "4", "" ], "account_id" => @sales.id.to_s, "format" => "csv" })
    assert_equal({ "preset" => "last_month", "compare_count" => "11", "show_codes" => "0", "tracking_option_ids" => [ "4" ],
                   "account_id" => @sales.id.to_s }, report.options)
  end

  test "a point-in-time report saved as of today keeps following today" do
    report = save_report(name: "Position", report_type: "balance_sheet", options: {})
    assert_equal({}, report.options)
    dated = save_report(name: "Year end", report_type: "balance_sheet", options: { "as_of" => "2025-12-31" })
    assert_equal({ "to" => "2025-12-31" }, dated.options)
  end

  test "running one is its report's settings plus which saved report it is" do
    report = save_report
    assert_equal({ "preset" => "last_month", "compare_count" => "3", "saved" => report.id }, report.run_params)
    assert_equal "Profit and loss", report.kind
  end

  test "sections can be hidden, but only ones the report has" do
    report = save_report(hidden_sections: [ "Operating expenses", "", "Bogus" ])
    assert_equal [ "Operating expenses" ], report.reload.hidden_sections
    assert_equal [ "Income", "Cost of goods sold", "Operating expenses", "Other income", "Other expenses" ], report.sections
  end

  test "favourites come first, then by name" do
    save_report(name: "B")
    save_report(name: "A")
    save_report(name: "C", favorite: true)
    assert_equal %w[C A B], @org.saved_reports.ordered.map(&:name)
    assert_equal %w[C], @org.saved_reports.favorites.map(&:name)
  end

  test "they go when the organisation does" do
    org = Organization.create!(name: "Passing through")
    org.saved_reports.create!(name: "x", report_type: "trial_balance")
    assert_difference -> { SavedReport.count }, -1 do
      org.destroy!
    end
  end
end
