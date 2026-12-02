class Api::V1::PaymentsController < Api::V1::BaseController
  def index
    scope = payments.order(paid_on: :desc, id: :desc)
    scope = scope.where(document_id: params[:document_id])         if params[:document_id].present?
    scope = scope.where(bank_account_id: params[:bank_account_id]) if params[:bank_account_id].present?
    @payments = paginate(updated_since(between_dates(scope, :paid_on))).preload(document: :documentable)
  end

  def show
    @payment = payments.find(params[:id])
  end

  private

  def payments = Payment.where(organization: Current.organization)
end
