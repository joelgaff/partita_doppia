# What every report page's controller shares. A report that needs nothing but
# its options has an empty controller: `show` builds the class the catalogue
# names for it, and the page is `reports/base/show` unless the controller has
# a `show` template of its own. One that reports on something (an account, a
# contact, a bank account) defines `show` and hands `render_report` the report.
class Reports::BaseController < ApplicationController
  helper_method :report_table, :saved_report, :report_type

  def show
    render_report report_class.new(organization: Current.organization, options: report_options(defaults: report_class.defaults))
  end

  protected

  # Which report this controller serves, as the catalogue and saved reports name it.
  def report_type = Reports::Catalog.for_controller(controller_name)&.key || controller_name.singularize

  def report_class = Reports::Catalog[report_type].report_class

  # The saved report this page was opened from, when it is one of this kind.
  def saved_report
    return @saved_report if defined?(@saved_report)
    @saved_report = params[:saved].presence && Current.organization.saved_reports.find_by(id: params[:saved], report_type: report_type)
  end

  # The report's table as this page shows it: a saved report gives it its name and hides the sections it was told to.
  def report_table
    @report_table ||= begin
      table = @report.to_table
      saved_report ? table.titled(saved_report.name).without_sections(saved_report.hidden_sections) : table
    end
  end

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
        export = Reports::CsvExport.new(report_table)
        send_data export.to_csv, filename: export.filename, type: "text/csv", disposition: "attachment"
      end
      format.pdf do
        export = Reports::PdfExport.new(report_table, organization_name: Current.organization.name, decimals: @options.decimals)
        send_data export.render, filename: export.filename, type: "application/pdf", disposition: "inline"
      end
    end
  end
end
