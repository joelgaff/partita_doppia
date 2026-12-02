class AddDueDateToBills < ActiveRecord::Migration[8.1]
  # A bill is due thirty days after its date unless it says otherwise: the
  # same terms payables aging assumed before bills carried a date of their own.
  def up
    add_column :bills, :due_date, :date
    execute <<~SQL.squish
      UPDATE bills SET due_date = (
        SELECT date(documents.date, '+30 days') FROM documents
        WHERE documents.documentable_type = 'Bill' AND documents.documentable_id = bills.id
      )
    SQL
  end

  def down
    remove_column :bills, :due_date
  end
end
