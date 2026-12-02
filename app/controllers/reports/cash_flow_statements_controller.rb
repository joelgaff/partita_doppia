class Reports::CashFlowStatementsController < Reports::BaseController
  def show
    render_report Reports::CashFlowStatement.new(organization: Current.organization, options: report_options)
  end
end
