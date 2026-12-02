json.key "cash_projection"
json.title "Cash projection"
json.extract! @projection, :days, :today, :horizon
json.bank_account_ids @projection.bank_accounts.map(&:id)
json.starting_balance json_money(@projection.starting_balance)
json.owed_to_you json_money(@projection.owed_to_you)
json.to_pay json_money(@projection.to_pay)
json.ending_balance json_money(@projection.ending_balance)
json.items @projection.items do |item|
  json.extract! item, :date, :label
  json.amount json_money(item.amount)   # positive is money in
  json.document json_record(item.document)
end
json.weeks @projection.weeks do |week|
  json.extract! week, :from, :to
  json.incoming json_money(week.incoming)
  json.outgoing json_money(week.outgoing)
  json.closing json_money(week.closing)
end
