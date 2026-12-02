json.extract! bank_transaction, :id, :bank_account_id, :posted_on, :payee, :description, :reference
json.amount json_money(bank_transaction.amount)   # in the statement's sign: money in is positive
json.status bank_transaction.status
json.document json_record(bank_transaction.document)
json.payment_ids bank_transaction.payments.map(&:id)
json.extract! bank_transaction, :bank_rule_id, :external_id, :created_at, :updated_at
