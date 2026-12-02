# Every figure in the statement's sign: money in the bank is positive, money owed on a card negative.
json.array! @rows do |row|
  json.bank_account_id row.bank_account.id
  json.name row.bank_account.name
  json.ledger_balance json_money(row.ledger_balance)
  json.statement_balance json_money(row.statement_balance)
  json.statement_balance_at row.statement_balance_at
  json.difference json_money(row.difference)
  json.unmatched_count row.unmatched_count
  json.unmatched_total json_money(row.unmatched_total)
end
