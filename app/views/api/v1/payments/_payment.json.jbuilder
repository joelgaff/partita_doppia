json.extract! payment, :id, :document_id
json.document_type payment.document.documentable_type.underscore
json.direction payment.direction   # "received" on an invoice, "made" on a bill
json.amount json_money(payment.amount)
json.extract! payment, :paid_on, :bank_account_id, :bank_transaction_id, :reference, :memo, :created_at, :updated_at
