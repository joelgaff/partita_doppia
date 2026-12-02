json.extract! account, :id, :code, :name
json.type account.type.demodulize.downcase
json.report_section account.report_section
json.description account.description
json.archived account.archived?
json.bank_account_id account.bank_account&.id
json.extract! account, :created_at, :updated_at
