json.extract! tracking_category, :id, :name, :active, :position
json.options tracking_category.options do |option|
  json.extract! option, :id, :name, :active, :position
end
json.extract! tracking_category, :created_at, :updated_at
