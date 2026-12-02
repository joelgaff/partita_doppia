class CreateAuditEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :audit_events do |t|
      t.references :organization, null: false, foreign_key: true
      t.references :user, foreign_key: { on_delete: :nullify }
      t.string  :subject_type, null: false
      t.bigint  :subject_id
      t.string  :subject_label, null: false, default: ""   # kept, so the log still reads after the record is gone
      t.string  :action, null: false
      t.json    :changed_fields, null: false, default: {}   # { field => [ from, to ] }, or "changed" for a secret
      t.boolean :settled, null: false, default: false       # a document that had a payment or a matched bank line at the time
      t.datetime :created_at, null: false
    end
    add_index :audit_events, %i[organization_id created_at]
    add_index :audit_events, %i[subject_type subject_id]
  end
end
