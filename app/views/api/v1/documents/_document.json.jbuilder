type = document.documentable
json.id document.id
json.type document.documentable_type.underscore
json.number type.number if type.respond_to?(:number)
json.date document.date
json.due_date type.due_date if type.respond_to?(:due_date)
json.extract! document, :state, :status, :voided_at, :contact_id
json.name document.counterparty
json.extract! document, :reference, :memo
json.subtotal json_money(document.subtotal)
json.tax_amount json_money(document.tax_amount)
json.total json_money(document.total)
if document.settleable?
  json.amount_paid json_money(document.paid_amount)
  json.balance_due json_money(document.balance_due)
end
json.extract! document, :source, :billable_to_id

case type
when Invoice
  json.extract! type, :sent_at, :receivable_account_id
  json.shared document.live_share.present?   # a public link that still works; the link itself is never served
when Bill              then json.extract! type, :payable_account_id
when Expense, Deposit  then json.extract! type, :bank_account_id
when Transfer          then json.extract! type, :from_bank_account_id, :to_bank_account_id
when JournalEntry      then json.extract! type, :narrative, :cash_basis
end

if type.is_a?(JournalEntry)
  json.lines type.lines do |line|
    json.extract! line, :id, :account_id
    json.debit json_money(line.debit_amount)
    json.credit json_money(line.credit_amount)
    json.extract! line, :memo, :tracking_option_ids
  end
else
  json.lines(type.line_items? ? document.line_items : []) do |line|
    json.extract! line, :id, :description
    json.quantity json_rate(line.quantity)
    json.unit_amount json_rate(line.unit_amount)
    json.amount json_money(line.amount)
    json.tax_amount json_money(line.tax_total)
    json.extract! line, :account_id, :tax_rate_id, :tracking_option_ids
    json.rebills_document_id line.rebills_document_id
  end
end
json.extract! document, :created_at, :updated_at
