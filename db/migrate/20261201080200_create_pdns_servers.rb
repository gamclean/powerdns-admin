class CreatePdnsServers < ActiveRecord::Migration[8.1]
  def change
    create_table :pdns_servers do |t|
      t.string :name, null: false
      t.string :base_url, null: false
      t.string :server_id, null: false, default: "localhost"
      t.text :api_key, null: false
      t.string :default_soa_edit_api, null: false, default: "DEFAULT"
      t.json :default_nameservers, null: false, default: []
      t.boolean :is_default, null: false, default: false
      t.datetime :last_health_check_at
      t.string :last_health_status

      t.timestamps
    end

    add_index :pdns_servers, :name, unique: true
    add_index :pdns_servers, :is_default
  end
end
