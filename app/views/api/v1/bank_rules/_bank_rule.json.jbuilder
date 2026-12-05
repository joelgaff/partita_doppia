json.extract! bank_rule, :id, :name, :position, :active, :auto_apply, :match_all, :amount_sign, :bank_account_id,
              :action_kind, :contact_id, :account_id, :tax_rate_id, :transfer_bank_account_id, :billable_to_id, :tracking_option_ids
json.conditions bank_rule.conditions do |condition|
  json.extract! condition, :field, :operator, :value, :value_to
end
json.extract! bank_rule, :created_at, :updated_at
