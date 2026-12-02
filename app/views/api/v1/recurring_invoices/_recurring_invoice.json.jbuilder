json.extract! recurring_invoice, :id, :client_name, :contact_id, :receivable_account_id, :frequency, :interval, :next_run_on, :end_on,
              :active, :net_days, :approve_on_generate, :email_on_generate
json.lines recurring_invoice.line_items do |line|
  json.extract! line, :id, :description
  json.quantity json_rate(line.quantity)
  json.unit_amount json_rate(line.unit_amount)
  json.amount json_money(line.amount)
  json.extract! line, :account_id, :tax_rate_id, :tracking_option_ids
end
json.extract! recurring_invoice, :created_at, :updated_at
