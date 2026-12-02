class Reports::BudgetVariancesController < Reports::BaseController
  def show
    report = Reports::BudgetVariance.new(organization: Current.organization, options: report_options(defaults: Reports::BudgetVariance.defaults))
    return nothing_to_report unless report.budget
    render_report report
  end
end
