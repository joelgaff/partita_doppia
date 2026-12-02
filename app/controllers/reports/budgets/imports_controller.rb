# A Xero Budget Manager export, uploaded into a budget.
class Reports::Budgets::ImportsController < ApplicationController
  MAX_BYTES    = 1.megabyte
  SHOWN_ERRORS = 5   # the rest are counted: the message travels in a cookie

  def create
    budget = Current.organization.budgets.find_by(id: params[:budget_id]) or return head :not_found
    file   = params[:file]
    return redirect_to edit_reports_budget_path(budget), alert: "Choose the file Xero's Budget Manager exported." unless file.respond_to?(:read)

    return redirect_to edit_reports_budget_path(budget), alert: "That file is too large to be a budget export (over 1 MB)." if file.size > MAX_BYTES

    import = Imports::XeroBudgetService.new(file.read.force_encoding("UTF-8").delete_prefix("\uFEFF"), budget: budget)
    result = import.call
    if result.created.zero? && result.errors.any?
      redirect_to edit_reports_budget_path(budget), alert: problems(result.errors).join(". ")
    else
      said = [ "#{helpers.pluralize(result.created, 'figure')} imported", *problems(result.errors) ].join(". ")
      redirect_to edit_reports_budget_path(budget, start: import.months.first&.strftime("%Y-%m")), notice: "#{said}."
    end
  rescue CSV::MalformedCSVError
    redirect_to edit_reports_budget_path(budget), alert: "That file couldn't be read as CSV. Export the budget from Xero as CSV, or save the spreadsheet as CSV first."
  end

  private

  def problems(errors)
    errors.first(SHOWN_ERRORS) + (errors.size > SHOWN_ERRORS ? [ "and #{errors.size - SHOWN_ERRORS} more" ] : [])
  end
end
