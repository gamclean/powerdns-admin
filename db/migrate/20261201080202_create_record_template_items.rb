class CreateRecordTemplateItems < ActiveRecord::Migration[8.1]
  def change
    create_table :record_template_items do |t|
      t.references :record_template, null: false, foreign_key: { on_delete: :cascade }
      t.string :name, null: false
      t.string :record_type, null: false
      t.integer :ttl, null: false, default: 3600
      t.string :content, null: false
      t.integer :priority
      t.boolean :disabled, null: false, default: false

      t.timestamps
    end

    add_index :record_template_items, [ :record_template_id, :record_type ]
  end
end
