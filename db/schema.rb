# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_01_080204) do
  create_table "app_settings", force: :cascade do |t|
    t.string "key", null: false
    t.text "value"
    t.string "value_type", default: "string", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_app_settings_on_key", unique: true
  end

  create_table "audit_logs", force: :cascade do |t|
    t.integer "user_id"
    t.integer "pdns_server_id"
    t.string "action", null: false
    t.string "target_type", null: false
    t.string "target_identifier", null: false
    t.json "before_state"
    t.json "after_state"
    t.string "ip_address"
    t.datetime "created_at", null: false
    t.index ["action"], name: "index_audit_logs_on_action"
    t.index ["created_at"], name: "index_audit_logs_on_created_at"
    t.index ["pdns_server_id"], name: "index_audit_logs_on_pdns_server_id"
    t.index ["target_identifier"], name: "index_audit_logs_on_target_identifier"
    t.index ["target_type", "target_identifier"], name: "index_audit_logs_on_target_type_and_target_identifier"
    t.index ["user_id"], name: "index_audit_logs_on_user_id"
  end

  create_table "pdns_servers", force: :cascade do |t|
    t.string "name", null: false
    t.string "base_url", null: false
    t.string "server_id", default: "localhost", null: false
    t.text "api_key", null: false
    t.string "default_soa_edit_api", default: "DEFAULT", null: false
    t.json "default_nameservers", default: [], null: false
    t.boolean "is_default", default: false, null: false
    t.datetime "last_health_check_at"
    t.string "last_health_status"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["is_default"], name: "index_pdns_servers_on_is_default"
    t.index ["name"], name: "index_pdns_servers_on_name", unique: true
  end

  create_table "record_template_items", force: :cascade do |t|
    t.integer "record_template_id", null: false
    t.string "name", null: false
    t.string "record_type", null: false
    t.integer "ttl", default: 3600, null: false
    t.string "content", null: false
    t.integer "priority"
    t.boolean "disabled", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["record_template_id", "record_type"], name: "idx_on_record_template_id_record_type_4346cbbec9"
    t.index ["record_template_id"], name: "index_record_template_items_on_record_template_id"
  end

  create_table "record_templates", force: :cascade do |t|
    t.string "name", null: false
    t.text "description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_record_templates_on_name", unique: true
  end

  create_table "sessions", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "ip_address"
    t.string "user_agent"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_sessions_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "email_address", null: false
    t.string "password_digest", null: false
    t.string "name", null: false
    t.integer "role", default: 0, null: false
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email_address"], name: "index_users_on_email_address", unique: true
    t.index ["role"], name: "index_users_on_role"
  end

  add_foreign_key "audit_logs", "pdns_servers", on_delete: :nullify
  add_foreign_key "audit_logs", "users", on_delete: :nullify
  add_foreign_key "record_template_items", "record_templates", on_delete: :cascade
  add_foreign_key "sessions", "users"
end
