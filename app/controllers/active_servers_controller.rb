class ActiveServersController < ApplicationController
  def update
    server = PdnsServer.find_by(id: params[:pdns_server_id])
    if server
      session[:active_pdns_server_id] = server.id
      redirect_back fallback_location: root_path, notice: "Switched active server to #{server.name}."
    else
      redirect_back fallback_location: root_path, alert: "Selected PowerDNS server was not found."
    end
  end
end
