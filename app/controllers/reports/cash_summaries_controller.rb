class Reports::CashSummariesController < Reports::BaseController
  def show
    render_report Reports::CashSummary.new(organization: Current.organization, options: report_options(defaults: Reports::CashSummary.defaults))
  end
end
