# Invoices and bills: documents that are drafted, approved and paid off.
class Api::V1::SettleableDocumentsController < Api::V1::DocumentsController
  STATUSES = %w[draft open partial paid unpaid voided].freeze

  private

  def by_status(scope, status)
    case status
    when "draft"   then scope.live.draft
    when "open"    then scope.nothing_paid
    when "partial" then scope.part_paid
    when "paid"    then scope.paid_up
    when "unpaid"  then scope.unpaid
    else super
    end
  end

  def narrowed(scope)
    params[:number].present? ? scope.where(of_type(number: params[:number])) : scope
  end
end
