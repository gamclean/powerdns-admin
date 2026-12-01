class CreateAuditLogs < ActiveRecord::Migration[8.1]
  def change
    create_table :audit_logs do |t|
      t.references :user, null: true, foreign_key: { on_delete: :nullify }
      t.references :pdns_server, null: true, foreign_key: { on_delete: :nullify }
      t.string :action, null: false
      t.string :target_type, null: false
      t.string :target_identifier, null: false
      t.json :before_state
      t.json :after_state
      t.string :ip_address
      t.datetime :created_at, null: false
    end

    add_index :audit_logs, :created_at
    add_index :audit_logs, :action
    add_index :audit_logs, :target_identifier
    add_index :audit_logs, [ :target_type, :target_identifier ]
  end
end
