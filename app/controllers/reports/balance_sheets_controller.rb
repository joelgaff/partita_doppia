class Reports::BalanceSheetsController < Reports::BaseController
  def show
    render_report Reports::BalanceSheet.new(organization: Current.organization, options: report_options(defaults: { preset: nil }))
  end
end
