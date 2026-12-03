class Api::V1::InvoicesController < Api::V1::SettleableDocumentsController
  self.documentable_class = Invoice
  STATUSES = (superclass::STATUSES + %w[overdue]).freeze

  self.type_fields = %i[number due_date]
  slows_sending only: :send_email

  # Email it to the customer with the PDF attached, as the invoice page does.
  def send_email
    @document = documents.find(params[:id])
    given = fields(:email, :subject, :body, :copy_to, either: %i[to])   # `to` is one address, several with commas, or a list
    refuse "is a draft; approve it before emailing" if @document.draft?
    to = addresses(request.request_parameters["to"] || request.request_parameters.dig("email", "to"), :to) or return
    copy_to = given[:copy_to].to_s.strip.presence
    return if copy_to && addresses(copy_to, :copy_to).nil?
    InvoiceMailer.send_invoice(@document, to: to, subject: given[:subject].presence, body: given[:body].presence, bcc: copy_to).deliver_later
    @document.record_event!(:emailed, to: to.join(", "), subject: given[:subject].presence || InvoiceMailer.default_subject(@document), pdf: true, copy_to: copy_to)
    @document.invoice.mark_sent!(quietly: true)
    render_document
  end

  # Sent some other way than from here: by hand, by post, from another system.
  def mark_sent
    @document = documents.find(params[:id])
    refuse "is a draft; approve it before marking it sent" if @document.draft?
    @document.invoice.mark_sent!
    render_document
  end

  def mark_unsent
    @document = documents.find(params[:id])
    @document.invoice.mark_unsent!
    render_document
  end

  private

  def prepare(document)
    document.invoice.receivable_account = Current.organization.settings.receivable_account
    @document = document
    refuse "can't be made yet: pick your Accounts Receivable account under Settings first" if document.invoice.receivable_account.nil?
  end

  # Due in 30 days unless the request says when.
  def document_attributes
    super.tap do |attributes|
      next unless @document.new_record? && attributes.dig(:documentable_attributes, :due_date).blank?
      date = Date.iso8601(attributes[:date].to_s) rescue Date.current
      (attributes[:documentable_attributes] ||= {})[:due_date] = date + 30
    end
  end

  # As Invoice#status has it: unpaid and past due is overdue, not open.
  def by_status(scope, status)
    case status
    when "overdue" then scope.nothing_paid.where(of_type([ "due_date < ?", Date.current ]))
    when "open"    then scope.nothing_paid.where(of_type([ "due_date >= ?", Date.current ]))
    else super
    end
  end
end
