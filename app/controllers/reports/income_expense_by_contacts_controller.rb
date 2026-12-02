class Reports::IncomeExpenseByContactsController < Reports::BaseController
  def show
    render_report Reports::IncomeExpenseByContact.new(organization: Current.organization, options: report_options)
  end

  protected

  def report_type = "income_expense_by_contact"
end
