json.partial! "api/v1/accounts/account", account: @account
json.balance json_money(@account.balance)
