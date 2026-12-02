class Reports::EquitySummariesController < Reports::BaseController
  def show
    render_report Reports::EquitySummary.new(organization: Current.organization, options: report_options)
  end
end
