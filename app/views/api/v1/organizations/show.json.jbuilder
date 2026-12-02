settings = @organization.settings
json.extract! @organization, :id, :name
json.extract! settings, :financial_year_end_month, :lock_date, :invoice_prefix, :next_invoice_number,
              :receivable_account_id, :payable_account_id, :bank_account_id, :billable_income_account_id
