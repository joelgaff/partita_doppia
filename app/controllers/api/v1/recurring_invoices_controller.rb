class Api::V1::RecurringInvoicesController < Api::V1::BaseController
  FIELDS = %i[contact_id client_name net_days frequency interval next_run_on end_on active email_on_generate approve_on_generate].freeze
  slows_sending only: :run   # a recurring invoice may email what it makes

  LINES  = [ :id, :description, :quantity, :unit_amount, :account_id, :tax_rate_id, { tracking_option_ids: [] } ].freeze

  def index
    @recurring_invoices = paginate(Current.organization.recurring_invoices.order(:next_run_on, :id)).preload(line_items: :tracking_selections)
  end

  def show
    @recurring_invoice = recurring_invoice
  end

  def create
    @recurring_invoice = Current.organization.recurring_invoices.build(receivable_account: Current.organization.settings.receivable_account)
    @recurring_invoice.update!(attributes)
    render_created @recurring_invoice, api_v1_recurring_invoice_url(@recurring_invoice)
  end

  # `lines`, when sent, are its lines from then on.
  def update
    @recurring_invoice = recurring_invoice
    @recurring_invoice.update!(attributes)
    @recurring_invoice.line_items.reset
    render :show
  end

  def destroy
    recurring_invoice.destroy!
    head :no_content
  end

  # Make its invoice now, and move its next date on, as the schedule would.
  def run
    @document = recurring_invoice.generate!
    @document = Current.organization.documents.preload(:contact, :payments, :share, :documentable, { line_items: %i[tracking_selections tax_rate] }, events: :user).find(@document.id)
    response.headers["Location"] = api_v1_invoice_url(@document)
    render "api/v1/documents/show", status: :created
  end

  private

  def recurring_invoice = Current.organization.recurring_invoices.find(params[:id])

  def attributes
    given = fields(:recurring_invoice, *FIELDS, nested: { lines: LINES }).to_h
    return given unless given.key?("lines")
    lines = given.delete("lines")
    own_tracking!(lines.map { |line| line["tracking_option_ids"] })
    kept  = lines.filter_map { |line| line["id"].presence&.to_i }
    gone  = @recurring_invoice.line_items.reject { |line| line.new_record? || kept.include?(line.id) }.map { |line| { "id" => line.id, "_destroy" => true } }
    given.merge("line_items_attributes" => lines + gone)
  end
end
