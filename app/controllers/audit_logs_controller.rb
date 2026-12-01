class AuditLogsController < ApplicationController
  def index
    @users = User.order(:name)
    @actions = AuditLog.distinct.order(:action).pluck(:action)

    scope = AuditLog.includes(:user, :pdns_server).recent
    scope = scope.where(user_id: params[:user_id]) if params[:user_id].present?
    scope = scope.where(action: params[:action_name]) if params[:action_name].present?
    if params[:target].present?
      scope = scope.where("target_identifier LIKE ?", "%#{AuditLog.sanitize_sql_like(params[:target].strip)}%")
    end
    if params[:from].present?
      from_date = Date.parse(params[:from]) rescue nil
      scope = scope.where("created_at >= ?", from_date.beginning_of_day) if from_date
    end
    if params[:to].present?
      to_date = Date.parse(params[:to]) rescue nil
      scope = scope.where("created_at <= ?", to_date.end_of_day) if to_date
    end

    @audit_logs = scope.limit(100)
  end

  def show
    @audit_log = AuditLog.includes(:user, :pdns_server).find(params[:id])
  end
end
