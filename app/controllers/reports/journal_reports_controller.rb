class Reports::JournalReportsController < Reports::BaseController
  def show
    render_report Reports::JournalReport.new(organization: Current.organization, options: report_options, source: params[:source])
  end
end
