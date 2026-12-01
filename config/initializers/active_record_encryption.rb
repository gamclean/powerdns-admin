# Configure Active Record Encryption keys.
# Prefers Rails credentials or ACTIVE_RECORD_ENCRYPTION_* env vars;
# falls back to keys derived from secret_key_base for self-hosted simplicity.
Rails.application.config.after_initialize do
  creds = Rails.application.credentials.active_record_encryption || {}
  base = Rails.application.secret_key_base
  generator = ActiveSupport::KeyGenerator.new(base, iterations: 1000)

  primary_key = ENV["ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY"].presence ||
                creds[:primary_key].presence ||
                generator.generate_key("active_record_encryption_primary_key", 32).unpack1("H*")

  deterministic_key = ENV["ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY"].presence ||
                      creds[:deterministic_key].presence ||
                      generator.generate_key("active_record_encryption_deterministic_key", 32).unpack1("H*")

  key_derivation_salt = ENV["ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT"].presence ||
                        creds[:key_derivation_salt].presence ||
                        generator.generate_key("active_record_encryption_key_derivation_salt", 32).unpack1("H*")

  ActiveRecord::Encryption.configure(
    primary_key: primary_key,
    deterministic_key: deterministic_key,
    key_derivation_salt: key_derivation_salt
  )
end
