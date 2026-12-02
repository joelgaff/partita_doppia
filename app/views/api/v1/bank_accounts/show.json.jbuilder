json.partial! "api/v1/bank_accounts/bank_account", bank_account: @bank_account
json.balance json_money(@bank_account.balance)
