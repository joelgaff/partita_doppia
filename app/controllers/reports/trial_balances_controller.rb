class Reports::TrialBalancesController < Reports::BaseController
  def show
    render_report Reports::TrialBalance.new(organization: Current.organization, options: report_options(defaults: Reports::TrialBalance.defaults))
  end
end
