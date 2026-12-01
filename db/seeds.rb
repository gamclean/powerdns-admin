# Idempotent database seeds for PowerDNS Admin

admin_email = ENV.fetch("ADMIN_EMAIL", "admin@example.com")
admin_password = ENV.fetch("ADMIN_PASSWORD", "changeme123")

admin = User.find_or_initialize_by(email_address: admin_email)
admin.name = "Administrator"
admin.role = :admin
admin.active = true
if admin.new_record?
  admin.password = admin_password
  admin.password_confirmation = admin_password
end
admin.save!

server = PdnsServer.find_or_initialize_by(name: "Primary Authoritative")
if server.new_record?
  server.base_url = ENV.fetch("PDNS_API_URL", "http://127.0.0.1:8081")
  server.server_id = ENV.fetch("PDNS_SERVER_ID", "localhost")
  server.api_key = ENV.fetch("PDNS_API_KEY", "changeme-pdns-api-key")
  server.default_soa_edit_api = "DEFAULT"
  server.default_nameservers = %w[ns1.example.com. ns2.example.com.]
  server.is_default = true
  server.save!
end

template = RecordTemplate.find_or_create_by!(name: "Basic Web Hosting") do |t|
  t.description = "Standard web hosting records (apex A, www CNAME, mail A/MX, and SPF TXT)."
end

if template.record_template_items.empty?
  template.record_template_items.create!([
    { name: "@", record_type: "A", ttl: 3600, content: "192.0.2.10", disabled: false },
    { name: "www", record_type: "CNAME", ttl: 3600, content: "{{zone}}.", disabled: false },
    { name: "mail", record_type: "A", ttl: 3600, content: "192.0.2.20", disabled: false },
    { name: "@", record_type: "MX", ttl: 3600, priority: 10, content: "mail.{{zone}}.", disabled: false },
    { name: "@", record_type: "TXT", ttl: 3600, content: "v=spf1 mx -all", disabled: false }
  ])
end

AppSetting::DEFAULTS.each do |key, config|
  AppSetting.find_or_create_by!(key: key) do |setting|
    setting.value = config[:value]
    setting.value_type = config[:value_type]
  end
end

puts "Seeded PowerDNS Admin: #{admin_email}"
