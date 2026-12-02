class Reports::ProfitAndLossesController < Reports::BaseController
  def show
    render_report Reports::ProfitAndLoss.new(organization: Current.organization, options: report_options)
  end
end
