module Settings
  class UsersController < ApplicationController
    before_action :require_admin!
    before_action :set_user, only: %i[edit update destroy]

    def index
      @users = User.order(:name)
    end

    def new
      @user = User.new(role: :viewer, active: true)
    end

    def create
      @user = User.new(user_params)
      assign_role!(@user)
      if @user.save
        record_app_audit!(
          action: "user.create",
          target_type: "User",
          target_identifier: @user.email_address,
          after_state: user_snapshot(@user)
        )
        redirect_to settings_users_path, notice: "User '#{@user.name}' created."
      else
        render :new, status: :unprocessable_entity
      end
    end

    def edit
    end

    def update
      before = user_snapshot(@user)
      attrs = user_params
      if attrs[:password].blank?
        attrs = attrs.except(:password, :password_confirmation)
      end

      requested_role = params.dig(:user, :role).to_s
      if @user == current_user && ((requested_role.present? && requested_role != "admin") || ActiveModel::Type::Boolean.new.cast(attrs[:active]) == false)
        redirect_to edit_settings_user_path(@user), alert: "You cannot demote or deactivate your own account."
        return
      end

      @user.assign_attributes(attrs)
      assign_role!(@user)

      if @user.save
        @user.sessions.destroy_all unless @user.active?
        record_app_audit!(
          action: "user.update",
          target_type: "User",
          target_identifier: @user.email_address,
          before_state: before,
          after_state: user_snapshot(@user)
        )
        redirect_to settings_users_path, notice: "User '#{@user.name}' updated."
      else
        render :edit, status: :unprocessable_entity
      end
    end

    def destroy
      if @user == current_user
        redirect_to settings_users_path, alert: "You cannot delete your own account."
        return
      end

      email = @user.email_address
      before = user_snapshot(@user)
      @user.destroy!
      record_app_audit!(
        action: "user.delete",
        target_type: "User",
        target_identifier: email,
        before_state: before
      )
      redirect_to settings_users_path, notice: "User '#{email}' deleted."
    end

    private

    def set_user
      @user = User.find(params[:id])
    end

    def user_params
      params.require(:user).permit(:name, :email_address, :active, :password, :password_confirmation)
    end

    def assign_role!(user)
      requested_role = params.dig(:user, :role).to_s
      user.role = requested_role if User.roles.key?(requested_role)
    end

    def user_snapshot(user)
      user.slice(:id, :name, :email_address, :role, :active)
    end
  end
end
