class AddCashBasisToJournalEntries < ActiveRecord::Migration[8.1]
  def change
    add_column :journal_entries, :cash_basis, :boolean, default: true, null: false
  end
end
