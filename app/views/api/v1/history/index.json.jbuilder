json.array! @events do |event|
  json.id event.id
  json.at event.created_at
  json.actor event.actor
  json.extract! event, :user_id, :kind, :subject_type, :subject_id, :subject_label, :action
  json.changes event.changed_fields
  json.extract! event, :summary, :settled
end
