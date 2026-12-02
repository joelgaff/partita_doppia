class CreateSavedReports < ActiveRecord::Migration[8.1]
  def change
    create_table :saved_reports do |t|
      t.references :organization, null: false, foreign_key: true
      t.string  :report_type, null: false
      t.string  :name, null: false
      t.json    :options, null: false, default: {}
      t.json    :layout,  null: false, default: {}
      t.boolean :favorite, null: false, default: false
      t.timestamps
    end
    add_index :saved_reports, "organization_id, lower(name)", unique: true, name: "index_saved_reports_on_organization_and_name"
  end
end
