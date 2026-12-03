json.account_id @recoding.account.id
json.total json_money(@recoding.total)
json.lines @recoding.lines do |line|
  json.key line.key   # what POST /recodings takes in line_keys
  json.document json_record(line.document)
  json.date line.document.date
  json.name line.document.counterparty
  json.description line.description
  json.amount json_money(line.amount)
  json.billable_to_id line.document.billable_to_id
end
