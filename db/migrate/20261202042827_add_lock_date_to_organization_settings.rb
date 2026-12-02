class AddLockDateToOrganizationSettings < ActiveRecord::Migration[8.1]
  def change
    add_column :organization_settings, :lock_date, :date
  end
end
