class Reports::BankSummariesController < Reports::BaseController
  def show
    render_report Reports::BankSummary.new(organization: Current.organization, options: report_options)
  end
end
