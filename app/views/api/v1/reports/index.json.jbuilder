json.array! @entries do |entry|
  json.extract! entry, :key, :title
  json.description entry.blurb
  if entry.savable?
    json.point_in_time entry.report_class.as_of?
    json.requires Reports::Builder.requires(entry.key)
    json.options Reports::Builder.option_names(entry)
    json.sections entry.report_class.sections
  else
    json.options %w[days bank_account_ids]
  end
end
