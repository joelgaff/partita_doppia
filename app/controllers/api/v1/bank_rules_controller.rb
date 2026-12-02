class Api::V1::BankRulesController < Api::V1::BaseController
  def index
    @bank_rules = paginate(Current.organization.bank_rules.ordered).preload(:conditions, :tracking_selections)
  end

  def show
    @bank_rule = Current.organization.bank_rules.find(params[:id])
  end
end
