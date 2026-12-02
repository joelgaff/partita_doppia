# A report that is nothing without a budget: with none yet, the page says so.
class Reports::BudgetSummariesController < Reports::BaseController
  def show
    report = report_class.new(organization: Current.organization, options: report_options(defaults: report_class.defaults))
    return nothing_to_report unless report.budget
    render_report report
  end
end
