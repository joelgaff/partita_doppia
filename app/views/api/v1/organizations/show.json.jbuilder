json.extract! @organization, :id, :name
json.extract! @organization.settings, :financial_year_end_month, :lock_date, :invoice_prefix
