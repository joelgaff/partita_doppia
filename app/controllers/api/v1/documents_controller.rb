# What the six kinds of document share. A subclass names its type and adds the
# filters only it has; the views are these ones, by template inheritance.
class Api::V1::DocumentsController < Api::V1::BaseController
  class_attribute :documentable_class
  STATUSES = %w[voided].freeze

  def index
    scope = by_status(documents.chronological, choice(:status, self.class::STATUSES))
    scope = scope.where(contact_id: params[:contact_id]) if params[:contact_id].present?
    scope = narrowed(between_dates(scope, :date))
    @documents = paginate(updated_since(scope)).preload(*preloads)
  end

  def show
    @document = documents.preload(*preloads, events: :user).find(params[:id])
  end

  private

  def documents = Current.organization.documents.where(documentable_type: documentable_class.name)

  # Everything a page of documents reads, loaded once.
  def preloads = [ :contact, :payments, :share, :documentable, { line_items: %i[tracking_selections tax_rate] } ]

  def by_status(scope, status)
    status == "voided" ? scope.voided : scope
  end

  # A subclass's own filters.
  def narrowed(scope) = scope

  # This type's rows that match, for narrowing by something the type holds.
  def of_type(conditions) = { documentable_id: documentable_class.where(conditions).select(:id) }
end
