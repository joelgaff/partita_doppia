class Reports::BillableExpensesOutstandingController < Reports::BaseController
  def show
    render_report Reports::BillableExpensesOutstanding.new(organization: Current.organization, options: report_options(defaults: { preset: nil }))
  end

  protected

  def report_type = "billable_expenses_outstanding"
end
