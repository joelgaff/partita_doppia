json.array! @budgets do |budget|
  json.partial! "api/v1/budgets/budget", budget: budget, months: @months[budget.id]
end
