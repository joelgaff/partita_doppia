# Account transactions: one account's ledger, or with account_id=all every
# account's (the general ledger in detail).
class Reports::GeneralLedgersController < Reports::BaseController
  def show
    report_options
    @accounts = Plutus::Account.where(tenant: Current.organization).order(:type, :code, :name)
    return nothing_to_report if @accounts.empty?
    @account = (@accounts.find_by(id: params[:account_id]) || @accounts.first) unless every_account?
    render_report report_class.new(organization: Current.organization, **subject, options: @options)
  end

  private

  def every_account? = params[:account_id] == "all"
  def subject        = { accounts: [ @account ].compact }
end
