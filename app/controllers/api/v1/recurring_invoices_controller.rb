class Api::V1::RecurringInvoicesController < Api::V1::BaseController
  def index
    @recurring_invoices = paginate(Current.organization.recurring_invoices.order(:next_run_on, :id)).preload(line_items: :tracking_selections)
  end

  def show
    @recurring_invoice = Current.organization.recurring_invoices.find(params[:id])
  end
end
