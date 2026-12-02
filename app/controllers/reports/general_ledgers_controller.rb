# Account transactions: one account's ledger, or with account_id=all every
# account's (the general ledger in detail).
class Reports::GeneralLedgersController < Reports::BaseController
  def show
    report_options
    @accounts = Plutus::Account.where(tenant: Current.organization).order(:type, :code, :name)
    return nothing_to_report if @accounts.empty?
    @account = (@accounts.find_by(id: params[:account_id]) || @accounts.first) unless params[:account_id] == "all"
    render_report Reports::GeneralLedger.new(organization: Current.organization, accounts: [ @account ].compact, options: @options)
  end
end
