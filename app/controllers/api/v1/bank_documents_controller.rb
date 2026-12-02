# Expenses and deposits: money straight in or out of one bank account.
class Api::V1::BankDocumentsController < Api::V1::DocumentsController
  private

  def narrowed(scope)
    params[:bank_account_id].present? ? scope.where(of_type(bank_account_id: params[:bank_account_id])) : scope
  end
end
