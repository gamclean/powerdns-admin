class DashboardController < ApplicationController
  def index
    @zones = []
    @zone_counts = { total: 0, native: 0, master: 0, slave: 0 }
    @dnssec_counts = { signed: 0, unsigned: 0 }
    @server_info = nil
    @stats = {}
    @connection_error = nil

    return unless active_server

    begin
      client = pdns_client
      @server_info = client.health_check
      @zones = Array(client.list_zones)
      @zone_counts = {
        total: @zones.size,
        native: @zones.count { |z| z["kind"].to_s.casecmp("Native").zero? },
        master: @zones.count { |z| %w[master primary].include?(z["kind"].to_s.downcase) },
        slave: @zones.count { |z| %w[slave secondary].include?(z["kind"].to_s.downcase) }
      }

      signed_count = @zones.count { |z| z["dnssec"] }
      @dnssec_counts = { signed: signed_count, unsigned: @zones.size - signed_count }

      raw_stats = Array(client.server_statistics)
      @stats = raw_stats.each_with_object({}) do |item, acc|
        acc[item["name"]] = item["value"] if item.is_a?(Hash) && item["name"].present?
      end

      active_server.update_columns(last_health_check_at: Time.current, last_health_status: "ok")
    rescue Powerdns::Error => e
      @connection_error = e.message
      active_server.update_columns(last_health_check_at: Time.current, last_health_status: "error")
    end
  end
end
