json.extract! bank_transaction, :id, :bank_account_id, :posted_on, :payee, :description, :reference
json.amount json_money(bank_transaction.amount)   # in the statement's sign: money in is positive
json.status bank_transaction.status
json.document json_record(bank_transaction.document)
json.payment_ids bank_transaction.payments.map(&:id)
if (best = suggestions_for(bank_transaction).first)   # the best of /suggestions, for a line still waiting
  json.suggestion { json.partial! "api/v1/bank_transactions/suggestion", suggestion: best }
else
  json.suggestion nil
end
json.extract! bank_transaction, :bank_rule_id, :external_id, :created_at, :updated_at
