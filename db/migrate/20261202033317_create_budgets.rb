class CreateBudgets < ActiveRecord::Migration[8.1]
  def change
    create_table :budgets do |t|
      t.references :organization, null: false, foreign_key: true
      t.references :tracking_option, foreign_key: true   # a budget for one event or class; nil is the whole organisation
      t.string :name, null: false
      t.timestamps
    end
    add_index :budgets, "organization_id, lower(name)", unique: true, name: "index_budgets_on_organization_and_name"

    create_table :budget_lines do |t|
      t.references :budget, null: false, foreign_key: true
      t.references :account, null: false, foreign_key: { to_table: :plutus_accounts }
      t.date    :month, null: false   # the first day of the month
      t.decimal :amount, precision: 15, scale: 2, null: false
      t.timestamps
    end
    add_index :budget_lines, %i[budget_id account_id month], unique: true
  end
end
