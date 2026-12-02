result = @outcome.result
json.bank_account_id @outcome.bank_account.id
json.extract! result, :imported, :duplicates, :errors, :rules_applied, :rules_suggested
json.statement_balance json_money(@outcome.statement_balance)   # the bank's own figure, when the file carried one
