module Settings
  class PdnsServersController < ApplicationController
    before_action :require_admin!
    before_action :set_server, only: %i[edit update destroy test_connection set_default]

    def index
      @servers = PdnsServer.ordered
    end

    def new
      @server = PdnsServer.new(server_id: "localhost", default_soa_edit_api: "DEFAULT")
    end

    def create
      @server = PdnsServer.new(server_params)
      if @server.save
        record_app_audit!(
          action: "server.create",
          target_type: "PdnsServer",
          target_identifier: @server.name,
          after_state: server_audit_snapshot(@server),
          pdns_server: @server
        )
        redirect_to settings_servers_path, notice: "PowerDNS server '#{@server.name}' added."
      else
        render :new, status: :unprocessable_entity
      end
    end

    def edit
    end

    def update
      before = server_audit_snapshot(@server)
      attrs = server_params
      attrs = attrs.except(:api_key) if attrs[:api_key].blank?

      if @server.update(attrs)
        record_app_audit!(
          action: "server.update",
          target_type: "PdnsServer",
          target_identifier: @server.name,
          before_state: before,
          after_state: server_audit_snapshot(@server),
          pdns_server: @server
        )
        redirect_to settings_servers_path, notice: "PowerDNS server '#{@server.name}' updated."
      else
        render :edit, status: :unprocessable_entity
      end
    end

    def destroy
      name = @server.name
      before = server_audit_snapshot(@server)
      @server.destroy!
      session.delete(:active_pdns_server_id) if session[:active_pdns_server_id].to_i == @server.id

      record_app_audit!(
        action: "server.delete",
        target_type: "PdnsServer",
        target_identifier: name,
        before_state: before
      )
      redirect_to settings_servers_path, notice: "PowerDNS server '#{name}' removed."
    end

    def test_connection
      info = Powerdns::Client.new(@server).health_check
      @server.update_columns(last_health_check_at: Time.current, last_health_status: "ok")
      redirect_to settings_servers_path, notice: "Connected to '#{@server.name}' (PowerDNS #{info['version']} / #{info['daemon_type']})."
    rescue Powerdns::NotFoundError => e
      @server.update_columns(last_health_check_at: Time.current, last_health_status: "error")
      hint = @server.server_id != "localhost" ? " Hint: PowerDNS Authoritative usually requires Server ID 'localhost'." : ""
      redirect_to settings_servers_path, alert: "Connection failed for '#{@server.name}': #{e.message}.#{hint}"
    rescue Powerdns::Error => e
      @server.update_columns(last_health_check_at: Time.current, last_health_status: "error")
      redirect_to settings_servers_path, alert: "Connection failed for '#{@server.name}': #{e.message}"
    end

    def set_default
      @server.update!(is_default: true)
      session[:active_pdns_server_id] = @server.id
      redirect_to settings_servers_path, notice: "'#{@server.name}' is now the default server."
    end

    private

    def set_server
      @server = PdnsServer.find(params[:id])
    end

    def server_params
      params.require(:pdns_server).permit(
        :name, :base_url, :server_id, :api_key,
        :default_soa_edit_api, :default_nameservers_text, :is_default
      )
    end

    def server_audit_snapshot(server)
      server.slice(:id, :name, :base_url, :server_id, :default_soa_edit_api, :default_nameservers, :is_default)
    end
  end
end
