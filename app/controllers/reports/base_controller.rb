class Reports::BaseController < ApplicationController
  protected

  # What the report was asked for, read from the query string. A report may
  # open on a preset of its own (`defaults: { preset: "this_month" }`); a
  # point-in-time report passes `preset: nil` and opens on today.
  def report_options(defaults: {})
    @options = Reports::Options.from_params(params, defaults: defaults,
                                            fiscal_year_end_month: Current.organization.settings.financial_year_end_month)
  end

  # The page, or the same table as a file.
  def render_report(report)
    @report = report
    respond_to do |format|
      format.html
      format.csv do
        export = Reports::CsvExport.new(report.to_table)
        send_data export.to_csv, filename: export.filename, type: "text/csv", disposition: "attachment"
      end
    end
  end

  def parse_range(default_from:)
    from = parse_date(:from, default: default_from)
    to   = parse_date(:to,   default: Date.current)
    [ from, to ]
  end

  def parse_date(key, default:)
    return default if params[key].blank?
    Date.parse(params[key])
  rescue ArgumentError
    default
  end
end
