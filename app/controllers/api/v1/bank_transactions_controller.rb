# Statement lines, as the bank sent them, with what each was matched to.
class Api::V1::BankTransactionsController < Api::V1::BaseController
  def index
    scope  = lines.order(posted_on: :desc, id: :desc)
    status = choice(:status, BankTransaction::STATUSES)
    scope  = scope.where(status: status) if status
    scope  = scope.where(bank_account_id: params[:bank_account_id]) if params[:bank_account_id].present?
    scope  = scope.matching(params[:q]) if params[:q].present?
    @bank_transactions = paginate(updated_since(between_dates(scope, :posted_on))).preload(:document, :payments)
  end

  def show
    @bank_transaction = lines.find(params[:id])
  end

  private

  def lines = Current.organization.bank_transactions
end
