class Api::V1::BankAccountsController < Api::V1::BaseController
  def index
    @bank_accounts = paginate(by_archived(Current.organization.bank_accounts.ordered)).includes(:account)
  end

  def show
    @bank_account = Current.organization.bank_accounts.find(params[:id])
  end
end
