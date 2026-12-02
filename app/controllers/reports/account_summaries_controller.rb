class Reports::AccountSummariesController < Reports::BaseController
  def show
    report_options
    @accounts = Plutus::Account.where(tenant: Current.organization).order(:type, :code, :name)
    @account  = @accounts.find_by(id: params[:account_id]) || @accounts.first
    return nothing_to_report unless @account
    render_report Reports::AccountSummary.new(organization: Current.organization, account: @account, options: @options)
  end
end
