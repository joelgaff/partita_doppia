# One bank account's books beside its statement as at a date. The statement
# balance may be typed in; `detail` lists every line behind the totals.
class Reports::BankReconciliationsController < Reports::BaseController
  def show
    report_options(defaults: Reports::BankReconciliation.defaults)
    @bank_accounts = Current.organization.bank_accounts.ordered.includes(:account).to_a
    @bank_account  = @bank_accounts.find { |b| b.id.to_s == params[:bank_account_id].to_s } || @bank_accounts.find { |b| !b.archived? } || @bank_accounts.first
    return nothing_to_report unless @bank_account
    render_report Reports::BankReconciliation.new(organization: Current.organization, bank_account: @bank_account, options: @options,
                                                  statement_balance: params[:statement_balance], detail: params[:detail] == "1")
  end
end
