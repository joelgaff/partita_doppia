class CreateApiIdempotencyKeys < ActiveRecord::Migration[8.1]
  def change
    create_table :api_idempotency_keys do |t|
      t.references :api_token, null: false, foreign_key: true, index: false
      t.string :key, null: false
      t.string :fingerprint, null: false
      t.integer :status, null: false
      t.text :body, null: false
      t.string :location
      t.datetime :created_at, null: false
    end
    add_index :api_idempotency_keys, %i[api_token_id key], unique: true
    add_index :api_idempotency_keys, :created_at
  end
end
