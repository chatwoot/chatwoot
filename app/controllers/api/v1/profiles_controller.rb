class Api::V1::ProfilesController < Api::BaseController
  include MfaEnforcementGuard

  before_action :set_user
  # show leaks pubsub_token, which grants realtime access; the rest of the
  # profile surface is equally off-limits to a token that MFA enforcement blocks.
  before_action :check_user_mfa_enforcement, if: :authenticate_by_access_token?

  def show; end

  def update
    return render_could_not_create_error('Invalid current password') unless current_password_verified?

    update_password! if password_params[:password].present?

    @user.assign_attributes(profile_params.except(:ui_settings))
    # Merge so a tab holding older settings cannot erase keys written since, like a pre-built Wrapped.
    @user.ui_settings = (@user.ui_settings || {}).merge(profile_params[:ui_settings].to_h) if profile_params.key?(:ui_settings)
    @user.custom_attributes.merge!(custom_attributes_params)
    @user.save!
  end

  def avatar
    @user.avatar.attachment.destroy! if @user.avatar.attached?
    @user.reload
  end

  def auto_offline
    @user.account_users.find_by!(account_id: auto_offline_params[:account_id]).update!(auto_offline: auto_offline_params[:auto_offline] || false)
  end

  def availability
    @user.account_users.find_by!(account_id: availability_params[:account_id]).update!(availability: availability_params[:availability])
  end

  def work_preferences
    preferences = work_preferences_params.except(:account_id)
    unless preferences.values.all? { |value| [true, false].include?(value) }
      return render_could_not_create_error(I18n.t('errors.account_user.invalid_work_preference'))
    end

    @user.account_users.find_by!(account_id: work_preferences_params[:account_id]).update!(preferences)
  end

  def set_active_account
    @user.account_users.find_by(account_id: profile_params[:account_id]).update(active_at: Time.now.utc)
    head :ok
  end

  def resend_confirmation
    @user.send_confirmation_instructions unless @user.confirmed?
    head :ok
  end

  def reset_access_token
    @user.access_token.regenerate_token
    @user.reload
  end

  private

  def set_user
    @user = current_user
  end

  def update_password!
    @user.update!(password_params.except(:current_password).merge(tokens: tokens_kept_after_password_change))
  end

  def tokens_kept_after_password_change
    return {} if authenticate_by_access_token?

    @user.tokens.slice(@token.client)
  end

  def current_password_verified?
    return true unless password_params[:password].present? || email_change_requested?

    @user.valid_password?(password_params[:current_password])
  end

  def email_change_requested?
    profile_params[:email].present? && profile_params[:email].to_s.strip.downcase != @user.email.downcase
  end

  def availability_params
    params.require(:profile).permit(:account_id, :availability)
  end

  def auto_offline_params
    params.require(:profile).permit(:account_id, :auto_offline)
  end

  def work_preferences_params
    params.require(:profile).permit(:account_id, :accepts_conversations, :accepts_calls)
  end

  def profile_params
    params.require(:profile).permit(
      :email,
      :name,
      :display_name,
      :avatar,
      :message_signature,
      :account_id,
      ui_settings: {}
    )
  end

  def custom_attributes_params
    params.require(:profile).permit(:phone_number)
  end

  def password_params
    params.require(:profile).permit(
      :current_password,
      :password,
      :password_confirmation
    )
  end
end
