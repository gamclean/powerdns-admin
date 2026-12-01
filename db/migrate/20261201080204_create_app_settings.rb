class CreateAppSettings < ActiveRecord::Migration[8.1]
  def change
    create_table :app_settings do |t|
      t.string :key, null: false
      t.text :value
      t.string :value_type, null: false, default: "string"

      t.timestamps
    end

    add_index :app_settings, :key, unique: true
  end
end
