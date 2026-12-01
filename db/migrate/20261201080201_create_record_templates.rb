class CreateRecordTemplates < ActiveRecord::Migration[8.1]
  def change
    create_table :record_templates do |t|
      t.string :name, null: false
      t.text :description

      t.timestamps
    end

    add_index :record_templates, :name, unique: true
  end
end
