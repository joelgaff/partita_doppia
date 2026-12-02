class Api::V1::AccountsController < Api::V1::BaseController
  TYPES = %w[asset liability equity revenue expense].freeze

  def index
    scope = by_archived(accounts.order(:code, :name))
    type  = choice(:type, TYPES)
    scope = scope.where(type: "Plutus::#{type.capitalize}") if type
    scope = scope.matching(params[:q]) if params[:q].present?
    @accounts = paginate(updated_since(scope)).includes(:bank_account)
  end

  def show
    @account = accounts.find(params[:id])
  end

  private

  def accounts = Current.organization.plutus_accounts
end
