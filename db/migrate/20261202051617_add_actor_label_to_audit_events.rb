class AddActorLabelToAuditEvents < ActiveRecord::Migration[8.1]
  def change
    add_column :audit_events, :actor_label, :string
  end
end
