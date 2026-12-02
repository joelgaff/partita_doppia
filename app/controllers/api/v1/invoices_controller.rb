class Api::V1::InvoicesController < Api::V1::SettleableDocumentsController
  self.documentable_class = Invoice
  STATUSES = (superclass::STATUSES + %w[overdue]).freeze

  self.type_fields = %i[number due_date]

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
