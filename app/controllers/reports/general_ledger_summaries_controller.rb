class Reports::GeneralLedgerSummariesController < Reports::BaseController
  def show
    render_report Reports::GeneralLedgerSummary.new(organization: Current.organization, options: report_options)
  end
end
