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

  # Against an invoice or a bill, through the usual bank account unless one is named.
  def create
    given    = fields(:payment, :document_id, :amount, :paid_on, :bank_account_id, :reference, :memo)
    raise InvalidParameter, "document_id is required: the invoice or bill being paid." if given[:document_id].blank?
    document = Current.organization.documents.find(given[:document_id])
    bank     = given[:bank_account_id].present? ? Current.organization.bank_accounts.find(given[:bank_account_id]) : Current.organization.settings.bank_account
    @payment = document.payments.create!(given.slice(:amount, :reference, :memo).merge(organization: Current.organization, bank_account: bank,
                                                                                       paid_on: given[:paid_on].presence || Date.current))
    render_created @payment, api_v1_payment_url(@payment)
  end

  # Its posting goes, and any statement line it settled returns to the queue.
  def destroy
    payments.find(params[:id]).unwind!
    head :no_content
  end

  private

  def payments = Payment.where(organization: Current.organization)
end
