# The Budget Manager: an organisation's budgets, and each one's grid of a
# figure per account and month.
class Reports::BudgetsController < ApplicationController
  before_action :set_budget, only: %i[show edit update destroy]

  def index
    @budgets = Current.organization.budgets.ordered.includes(:tracking_option)
  end

  def new
    @budget = Current.organization.budgets.build
  end

  def create
    @budget = Current.organization.budgets.build(budget_params)
    if @budget.save
      redirect_to edit_reports_budget_path(@budget), notice: "#{@budget.name} added. Fill in its figures below."
    else
      flash.now[:alert] = @budget.errors.full_messages.to_sentence
      render :new, status: :unprocessable_entity
    end
  end

  # A budget's page is its grid; as CSV it is the export: the months on the
  # page, in the layout Xero's Budget Manager uses.
  def show
    respond_to do |format|
      format.html { redirect_to edit_reports_budget_path(@budget, start: params[:start].presence) }
      format.csv do
        export = Budgets::CsvExport.new(grid)
        send_data export.to_csv, filename: export.filename, type: "text/csv", disposition: "attachment"
      end
    end
  end

  def edit
    @grid = grid
  end

  # The whole grid is posted; nothing is saved unless every cell reads.
  def update
    @budget.assign_attributes(budget_params) if params[:budget]
    result = nil
    saved  = Budget.transaction do
      next false unless @budget.save
      result = Budgets::SaveGrid.new(@budget, cells).call
      result.ok? || raise(ActiveRecord::Rollback)
    end

    if saved
      redirect_to edit_reports_budget_path(@budget, start: params[:start].presence), notice: saved_notice(result)
    else
      flash.now[:alert] = (@budget.errors.full_messages + result&.errors.to_a).to_sentence
      @grid, @typed = grid, cells
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @budget.destroy!
    redirect_to reports_budgets_path, notice: "#{@budget.name} deleted."
  end

  private

  def set_budget
    @budget = Current.organization.budgets.find_by(id: params[:id]) or head :not_found
  end

  def budget_params = params.require(:budget).permit(:name, :tracking_option_id)

  # { account_id => { "YYYY-MM" => typed } }, as plain strings. The keys are whatever accounts and
  # months the page showed, so nothing is permitted by name; SaveGrid checks every one.
  def cells
    rows = params[:cells]
    return {} unless rows.respond_to?(:each_pair)
    rows.each_pair.to_h do |account_id, by_month|
      [ account_id.to_s, by_month.respond_to?(:each_pair) ? by_month.each_pair.to_h { |month, typed| [ month.to_s, typed.to_s ] } : {} ]
    end
  end

  def grid = Budgets::Grid.new(@budget, start: start_month)

  def start_month
    Date.strptime(params[:start].to_s, "%Y-%m")
  rescue Date::Error
    nil
  end

  def saved_notice(result)
    changed = result.created + result.updated + result.removed
    changed.zero? ? "Saved." : "Saved: #{helpers.pluralize(changed, 'figure')} changed."
  end
end
