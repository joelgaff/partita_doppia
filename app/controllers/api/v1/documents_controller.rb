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

  def create
    @document = build_document
    @document.assign_attributes(document_attributes)
    @document.state = "approved" if @approve || !@document.documentable.draftable?
    @document.save!
    render_document status: :created, location: url_for(action: :show, id: @document.id)
  end

  # Only what is sent changes. `lines`, when sent, are the document's lines from
  # now on: one with an id is changed, one without is added, the rest go.
  def update
    @document = documents.find(params[:id])
    refuse "is voided and can't be changed" if @document.voided?
    attributes = document_attributes
    @approve && @document.draft? ? @document.update_and_approve!(attributes) : @document.update_and_repost!(attributes)
    render_document
  end

  def destroy
    documents.find(params[:id]).destroy!
    head :no_content
  end

  def approve
    @document = documents.find(params[:id])
    refuse "is already approved" unless @document.draft?
    @document.approve!
    render_document
  end

  def void
    @document = documents.find(params[:id])
    refuse "is already voided" if @document.voided?
    @document.void!
    render_document
  end

  private

  UNIVERSAL   = %i[contact_id contact_name date reference memo approve].freeze
  LINE_FIELDS = [ :id, :description, :quantity, :unit_amount, :account_id, :tax_rate_id, :rebills_document_id, { tracking_option_ids: [] } ].freeze

  class_attribute :type_fields, default: []       # what the type record takes (an invoice's number and due date)
  class_attribute :document_fields, default: []   # what this kind takes on the document besides (billable_to_id, a transfer's total)
  class_attribute :line_fields, default: LINE_FIELDS

  def build_document
    Current.organization.documents.build(date: Date.current, documentable: documentable_class.new).tap do |document|
      document.state = "draft" if document.documentable.draftable?
      prepare(document)
    end
  end

  # A subclass's defaults for a new document: the control account, the usual bank account.
  def prepare(_document); end

  # The body as the model takes it: the document's own fields, the type's under
  # documentable_attributes, and the lines as nested attributes.
  def document_attributes
    lines = line_fields.any? ? { lines: line_fields } : {}
    given = fields(documentable_class.model_name.singular, *UNIVERSAL, *document_fields, *type_fields, nested: lines).to_h.symbolize_keys
    @approve   = ActiveModel::Type::Boolean.new.cast(given.delete(:approve))
    attributes = given.except(:lines, *type_fields)
    attributes[:documentable_attributes] = given.slice(*type_fields) if (given.keys & type_fields).any?
    if given.key?(:lines)
      own_tracking!(given[:lines])
      attributes = attributes.deep_merge(lines_attributes(given[:lines]))
    end
    attributes
  end

  def lines_attributes(lines) = { line_items_attributes: replacing(@document.line_items, lines) }

  # Nested attributes for "these are the lines now": every line not named by id is marked to go.
  def replacing(existing, lines)
    kept = lines.filter_map { |line| line["id"].presence&.to_i }
    lines.map(&:to_h) + existing.reject { |line| line.new_record? || kept.include?(line.id) }.map { |line| { "id" => line.id, "_destroy" => true } }
  end

  # A line may only carry this organization's tracking options: the model looks an option up by id alone.
  def own_tracking!(lines)
    ids = lines.flat_map { |line| Array(line["tracking_option_ids"]) }.compact_blank.map(&:to_i).uniq
    ours = TrackingOption.joins(:tracking_category).where(tracking_categories: { organization_id: Current.organization.id }, id: ids).count
    raise ActiveRecord::RecordNotFound if ours != ids.size
  end

  # A rule of the books says no: 422, with the document as the subject.
  def refuse(reason)
    @document.errors.add(:base, reason)
    raise ActiveRecord::RecordInvalid.new(@document)
  end

  def render_document(status: :ok, location: nil)
    @document = documents.preload(*preloads, events: :user).find(@document.id)
    response.headers["Location"] = location if location
    render :show, status: status
  end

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
