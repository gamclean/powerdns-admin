module Settings
  class DiagnosticsController < ApplicationController
    before_action :require_active_server!
    before_action :require_operator!, only: :flush_cache

    def show
      @config = []
      @statistics = []
      @server_info = nil
      @connection_error = nil

      begin
        client = pdns_client
        @server_info = client.health_check
        @config = Array(client.server_config).sort_by { |c| c["name"].to_s }
        @statistics = Array(client.server_statistics).sort_by { |s| s["name"].to_s }
      rescue Powerdns::Error => e
        @connection_error = e.message
      end
    end

    def flush_cache
      domain = params[:domain].to_s.strip
      if domain.blank?
        redirect_to settings_diagnostics_path, alert: "Please enter a domain name to flush."
        return
      end

      result = pdns_mutator.flush_cache(domain)
      count = result.is_a?(Hash) ? result["count"] : nil
      msg = count ? "Flushed #{count} cached entries for #{domain}." : "Cache flushed for #{domain}."
      redirect_to settings_diagnostics_path, notice: msg
    rescue Powerdns::Error => e
      redirect_to settings_diagnostics_path, alert: e.message
    end
  end
end
