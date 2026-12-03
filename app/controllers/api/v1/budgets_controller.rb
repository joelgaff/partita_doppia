class Api::V1::BudgetsController < Api::V1::BaseController
  def index
    @budgets = paginate(Current.organization.budgets.ordered)
    lines    = BudgetLine.where(budget_id: @budgets.map(&:id)).group(:budget_id)
    @months  = lines.minimum(:month).merge(lines.maximum(:month)) { |_, first, last| first..last }   # every budget's months in two queries
  end

  def show
    @budget = budget
  end

  def create
    save Current.organization.budgets.build, status: :created
  end

  # `lines` set the figures they name: an amount sets it, null clears it, a figure not named stays.
  def update
    save budget
  end

  def destroy
    budget.destroy!
    head :no_content
  end

  private

  def budget = Current.organization.budgets.find(params[:id])

  # The name and the figures together, or neither: Budgets::SaveGrid checks every figure, as the budget page's grid does.
  def save(budget, status: :ok)
    given = fields(:budget, :name, :tracking_option_id, nested: { lines: %i[account_id month amount] })
    own_tracking!(given[:tracking_option_id])
    Budget.transaction do
      budget.update!(given.slice(:name, :tracking_option_id))
      cells  = Array(given[:lines]).each_with_object({}) { |line, by_account| (by_account[line[:account_id].to_s] ||= {})[line[:month].to_s.first(7)] = line[:amount].to_s }
      result = Budgets::SaveGrid.new(budget, cells).call
      unless result.ok?
        budget.errors.add(:base, result.errors.to_sentence)
        raise ActiveRecord::RecordInvalid.new(budget)
      end
    end
    @budget = budget.reload
    response.headers["Location"] = api_v1_budget_url(@budget) if status == :created
    render :show, status: status
  end
end
