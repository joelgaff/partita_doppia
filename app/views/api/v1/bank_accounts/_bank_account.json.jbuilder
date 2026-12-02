json.extract! bank_account, :id, :name, :code, :kind, :institution, :last_four, :account_id
json.archived bank_account.archived?
json.statement_balance json_money(bank_account.statement_balance)
json.statement_balance_at bank_account.statement_balance_at
json.fed bank_account.feed_account_id.present?   # a bank feed fills it; how the feed is reached is never served
json.feed_synced_at bank_account.feed_synced_at
json.extract! bank_account, :created_at, :updated_at
