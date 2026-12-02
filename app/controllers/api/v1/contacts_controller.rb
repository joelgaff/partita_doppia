class Api::V1::ContactsController < Api::V1::BaseController
  def index
    scope = Current.organization.contacts.ordered
    kind  = choice(:kind, %w[customer vendor])
    scope = scope.public_send(kind.pluralize) if kind
    scope = scope.matching(params[:q]) if params[:q].present?
    @contacts = paginate(updated_since(scope))
  end

  def show
    @contact = Current.organization.contacts.find(params[:id])
  end
end
