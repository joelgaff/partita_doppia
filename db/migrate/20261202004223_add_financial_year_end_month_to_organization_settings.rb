class AddFinancialYearEndMonthToOrganizationSettings < ActiveRecord::Migration[8.1]
  def change
    add_column :organization_settings, :financial_year_end_month, :integer, null: false, default: 12
  end
end
