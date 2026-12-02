json.partial! "api/v1/budgets/budget", budget: @budget
json.lines @budget.lines.sort_by { |line| [ line.month, line.account_id ] } do |line|
  json.extract! line, :account_id, :month
  json.amount json_money(line.amount)   # as the profit and loss shows it
end
