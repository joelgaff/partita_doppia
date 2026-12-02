class Reports::LedgerExceptionsController < Reports::BaseController
  def show
    render_report Reports::LedgerExceptions.new(organization: Current.organization, options: report_options(defaults: Reports::LedgerExceptions.defaults))
  end

  protected

  def report_type = "ledger_exceptions"
end
