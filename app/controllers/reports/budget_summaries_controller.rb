class Reports::BudgetSummariesController < Reports::BaseController
  def show
    report = Reports::BudgetSummary.new(organization: Current.organization, options: report_options(defaults: Reports::BudgetSummary.defaults))
    return nothing_to_report unless report.budget
    render_report report
  end
end
