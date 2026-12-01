class ApplicationController < ActionController::Base
  include Authentication
  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  before_action :ensure_active_user

  helper_method :current_user, :active_server, :available_servers

  private

  def current_user
    Current.user
  end

  def ensure_active_user
    if current_user && !current_user.active?
      terminate_session
      redirect_to new_session_path, alert: "Your account has been deactivated."
    end
  end

  def available_servers
    @available_servers ||= PdnsServer.ordered
  end

  def active_server
    @active_server ||= begin
      if session[:active_pdns_server_id].present?
        PdnsServer.find_by(id: session[:active_pdns_server_id]) || PdnsServer.default_server
      else
        PdnsServer.default_server
      end
    end
  end

  def require_active_server!
    return if active_server.present?

    redirect_to settings_servers_path, alert: "Please configure a PowerDNS server first."
  end

  def require_operator!
    return if current_user&.can_manage_dns?

    respond_to do |format|
      format.html { redirect_back fallback_location: root_path, alert: "You do not have permission to perform this action (Operator or Admin role required)." }
      format.turbo_stream { head :forbidden }
      format.json { render json: { error: "Forbidden" }, status: :forbidden }
    end
  end

  def require_admin!
    return if current_user&.can_manage_settings?

    respond_to do |format|
      format.html { redirect_to root_path, alert: "Administrator privileges are required to access this section." }
      format.turbo_stream { head :forbidden }
      format.json { render json: { error: "Forbidden" }, status: :forbidden }
    end
  end

  def pdns_client(server = active_server)
    Powerdns::Client.new(server)
  end

  def pdns_mutator(server = active_server)
    Powerdns::ZoneMutator.new(
      pdns_server: server,
      user: current_user,
      ip_address: request.remote_ip
    )
  end

  def record_app_audit!(action:, target_type:, target_identifier:, before_state: nil, after_state: nil, pdns_server: nil)
    AuditLog.create!(
      user: current_user,
      pdns_server: pdns_server,
      action: action,
      target_type: target_type,
      target_identifier: target_identifier,
      before_state: before_state,
      after_state: after_state,
      ip_address: request.remote_ip
    )
  end
end
