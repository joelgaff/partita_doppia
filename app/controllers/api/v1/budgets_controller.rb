class Api::V1::BudgetsController < Api::V1::BaseController
  def index
    @budgets = paginate(Current.organization.budgets.ordered)
  end

  def show
    @budget = Current.organization.budgets.find(params[:id])
  end
end
