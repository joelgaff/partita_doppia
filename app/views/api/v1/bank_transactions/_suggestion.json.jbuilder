json.kind suggestion.kind
json.extract! suggestion, :score, :label
json.confident suggestion.confident?
json.target json_record(suggestion.target)
case suggestion.kind
when :transfer_pair then json.other_bank_account_id suggestion.target.bank_account_id
when :memory        then json.count suggestion.data.count
when :rule          then json.other_bank_account_id suggestion.target.transfer_bank_account_id if suggestion.target.action_kind == "Transfer"
end
# What accepting it would code the line to: ids to categorize with, and the names a reader knows.
made = case suggestion.kind
when :memory then suggestion.data.then { |hit| { account_id: hit.account.id, tax_rate_id: hit.tax_rate&.id, contact_name: hit.contact_name, tracking_option_ids: hit.tracking_option_ids, memo: hit.memo, billable_to: hit.billable_to_name } }
when :rule   then suggestion.target.then { |rule| { account_id: rule.account_id, tax_rate_id: rule.tax_rate_id, contact_name: rule.contact&.name, tracking_option_ids: rule.tracking_option_ids, memo: nil, billable_to: rule.billable_to&.name } unless rule.action_kind == "Transfer" }
else {}
end
if suggestion.coding && made
  json.coding made.merge(accounts: suggestion.coding.accounts, tracking: suggestion.coding.tracking.map(&:name))
else
  json.coding nil
end
