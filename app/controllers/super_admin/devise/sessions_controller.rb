# frozen_string_literal: true

class SuperAdmin::Devise::SessionsController < Devise::SessionsController
  helper SuperAdmin::BrandingHelper

  def new
    self.resource = resource_class.new(sign_in_params)
  end

  def create
    redirect_to(super_admin_session_path, flash: { error: @error_message }) && return unless valid_credentials?
    redirect_to(super_admin_session_path, flash: { error: @error_message }) && return unless mfa_satisfied?

    sign_in(:super_admin, @super_admin)
    flash.discard
    redirect_to super_admin_root_path
  end

  def destroy
    sign_out
    flash.discard
    redirect_to '/'
  end

  private

  def valid_credentials?
    @super_admin = SuperAdmin.find_by!(email: params[:super_admin][:email])
    raise StandardError, 'Invalid Password' unless @super_admin.valid_password?(params[:super_admin][:password])

    true
  rescue StandardError => e
    Rails.logger.error e.message
    @error_message = 'Invalid credentials. Please try again.'
    false
  end

  # Mirrors the MFA gate enforced on the regular user login path
  # (DeviseOverrides::SessionsController#create): a SuperAdmin with MFA enabled
  # must supply a valid OTP code or backup code before a session is issued.
  def mfa_satisfied?
    return true unless @super_admin.mfa_enabled?

    otp_attempt = params.dig(:super_admin, :otp_attempt).presence
    if otp_attempt.blank?
      @error_message = 'Two-factor authentication code required.'
      return false
    end

    verified = Mfa::AuthenticationService.new(user: @super_admin, otp_code: otp_attempt).authenticate ||
               Mfa::AuthenticationService.new(user: @super_admin, backup_code: otp_attempt).authenticate
    @error_message = 'Invalid two-factor authentication code.' unless verified
    verified
  end
end
