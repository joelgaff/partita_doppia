months = local_assigns.fetch(:months) { budget.months }
json.extract! budget, :id, :name, :tracking_option_id
json.first_month months&.first
json.last_month months&.last
json.extract! budget, :created_at, :updated_at
