json.extract! tax_rate, :id, :name
json.rate json_rate(tax_rate.rate)
json.extract! tax_rate, :xero_tax_type, :liability_account_id, :asset_account_id, :created_at, :updated_at
