module Settings
  class AppSettingsController < ApplicationController
    before_action :require_admin!

    def show
      @default_ttl = AppSetting.default_ttl
      @audit_log_retention_days = AppSetting.audit_log_retention_days
      @allowed_record_types = AppSetting.allowed_record_types
    end

    def update
      before = {
        default_ttl: AppSetting.default_ttl,
        audit_log_retention_days: AppSetting.audit_log_retention_days,
        allowed_record_types: AppSetting.allowed_record_types
      }

      default_ttl = [ params[:default_ttl].to_i, 1 ].max
      retention_days = [ params[:audit_log_retention_days].to_i, 1 ].max
      allowed_types = Array(params[:allowed_record_types]).map(&:upcase) & RecordTemplateItem::SUPPORTED_TYPES
      allowed_types = RecordTemplateItem::SUPPORTED_TYPES if allowed_types.empty?

      AppSetting.set("default_ttl", default_ttl, value_type: "integer")
      AppSetting.set("audit_log_retention_days", retention_days, value_type: "integer")
      AppSetting.set("allowed_record_types", allowed_types, value_type: "json")

      after = {
        default_ttl: default_ttl,
        audit_log_retention_days: retention_days,
        allowed_record_types: allowed_types
      }

      record_app_audit!(
        action: "setting.update",
        target_type: "Setting",
        target_identifier: "global_app_settings",
        before_state: before,
        after_state: after
      )

      redirect_to settings_app_path, notice: "Application settings saved."
    end
  end
end
