# Expenses and deposits: money straight in or out of one bank account.
class Api::V1::BankDocumentsController < Api::V1::DocumentsController
  self.type_fields = %i[bank_account_id]

  private

  # From (or into) the usual bank account unless the request names one.
  def prepare(document)
    document.documentable.bank_account = Current.organization.settings.bank_account
  end

  def narrowed(scope)
    params[:bank_account_id].present? ? scope.where(of_type(bank_account_id: params[:bank_account_id])) : scope
  end
end
