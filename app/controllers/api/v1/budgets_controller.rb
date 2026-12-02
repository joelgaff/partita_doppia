class Api::V1::BudgetsController < Api::V1::BaseController
  def index
    @budgets = paginate(Current.organization.budgets.ordered)
    lines    = BudgetLine.where(budget_id: @budgets.map(&:id)).group(:budget_id)
    @months  = lines.minimum(:month).merge(lines.maximum(:month)) { |_, first, last| first..last }   # every budget's months in two queries
  end

  def show
    @budget = Current.organization.budgets.find(params[:id])
  end
end
