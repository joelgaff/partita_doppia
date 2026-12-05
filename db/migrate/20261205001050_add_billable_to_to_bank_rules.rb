# The customer a rule's expenses are billed to, so a rule that codes a cost also flags it.
class AddBillableToToBankRules < ActiveRecord::Migration[8.1]
  def change
    add_reference :bank_rules, :billable_to, foreign_key: { to_table: :contacts }
  end
end
