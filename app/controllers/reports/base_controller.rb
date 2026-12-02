class Reports::BaseController < ApplicationController
  protected

  # What the report was asked for, read from the query string. A report may
  # open on a preset of its own (`defaults: { preset: "this_month" }`); a
  # point-in-time report passes `preset: nil` and opens on today.
  def report_options(defaults: {})
    @options = Reports::Options.from_params(params, defaults: defaults,
                                            fiscal_year_end_month: Current.organization.settings.financial_year_end_month)
  end

  # No account or category to report on: the page says so, a file is not found.
  def nothing_to_report
    head :not_found unless request.format.html?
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
      format.pdf do
        export = Reports::PdfExport.new(report.to_table, organization_name: Current.organization.name, decimals: @options.decimals)
        send_data export.render, filename: export.filename, type: "application/pdf", disposition: "inline"
      end
    end
  end
end
