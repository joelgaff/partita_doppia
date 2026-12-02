# A Xero Budget Manager export, uploaded into a budget.
class Reports::Budgets::ImportsController < ApplicationController
  def create
    budget = Current.organization.budgets.find_by(id: params[:budget_id]) or return head :not_found
    file   = params[:file]
    return redirect_to edit_reports_budget_path(budget), alert: "Choose the file Xero's Budget Manager exported." unless file.respond_to?(:read)

    import = Imports::XeroBudgetService.new(file.read.force_encoding("UTF-8").delete_prefix("\uFEFF"), budget: budget)
    result = import.call
    if result.created.zero? && result.errors.any?
      redirect_to edit_reports_budget_path(budget), alert: result.errors.to_sentence
    else
      said = [ "#{helpers.pluralize(result.created, 'figure')} imported", *result.errors ].join(". ")
      redirect_to edit_reports_budget_path(budget, start: import.months.first&.strftime("%Y-%m")), notice: "#{said}."
    end
  rescue CSV::MalformedCSVError
    redirect_to edit_reports_budget_path(budget), alert: "That file couldn't be read as CSV. Export the budget from Xero as CSV, or save the spreadsheet as CSV first."
  end
end
