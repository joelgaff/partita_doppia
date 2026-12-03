class Api::V1::ContactsController < Api::V1::BaseController
  FIELDS = %i[name kind email phone first_name last_name account_number tax_number address city region postal_code country notes].freeze

  def index
    scope = Current.organization.contacts.ordered
    kind  = choice(:kind, %w[customer vendor])
    scope = scope.public_send(kind.pluralize) if kind
    scope = scope.matching(params[:q]) if params[:q].present?
    @contacts = paginate(updated_since(scope))
  end

  def show
    @contact = contact
  end

  def create
    @contact = Current.organization.contacts.create!(fields(:contact, *FIELDS))
    render_created @contact, api_v1_contact_url(@contact)
  end

  def update
    @contact = contact
    @contact.update!(fields(:contact, *FIELDS))
    render :show
  end

  def destroy
    contact.destroy!
    head :no_content
  end

  private

  def contact = Current.organization.contacts.find(params[:id])
end
