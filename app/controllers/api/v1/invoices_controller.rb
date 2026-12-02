class Api::V1::InvoicesController < Api::V1::SettleableDocumentsController
  self.documentable_class = Invoice
  STATUSES = (superclass::STATUSES + %w[overdue]).freeze

  private

  # As Invoice#status has it: unpaid and past due is overdue, not open.
  def by_status(scope, status)
    case status
    when "overdue" then scope.nothing_paid.where(of_type([ "due_date < ?", Date.current ]))
    when "open"    then scope.nothing_paid.where(of_type([ "due_date >= ?", Date.current ]))
    else super
    end
  end
end
