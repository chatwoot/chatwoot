class Installation::OnboardingController < ApplicationController
  helper SuperAdmin::BrandingHelper
  before_action :ensure_installation_onboarding

  def index; end

  # Serializes concurrent onboarding attempts so at most one can create the first
  # SuperAdmin, without changing when the onboarding flag itself is cleared (only on
  # success, same as before, so a failed attempt can still be retried).
  ONBOARDING_LOCK_KEY = 'installation_onboarding_lock'.freeze
  ONBOARDING_LOCK_TTL = 30 # seconds; comfortably covers AccountBuilder#perform

  def create
    return redirect_to('/') unless acquire_onboarding_lock

    begin
      return redirect_to('/') if User.exists?(type: 'SuperAdmin')

      provision_first_account!
      ::Redis::Alfred.delete(::Redis::Alfred::TEKOMI_INSTALLATION_ONBOARDING)
    rescue StandardError => e
      redirect_to '/', flash: { error: e.message } and return
    ensure
      release_onboarding_lock
    end
    redirect_to '/'
  end

  private

  # First-run setup of the installation (one account, bounded by the license limits).
  def provision_first_account!
    Licensing::Installation.provision do
      AccountBuilder.new(
        account_name: onboarding_params.dig(:user, :company),
        user_full_name: onboarding_params.dig(:user, :name),
        email: onboarding_params.dig(:user, :email),
        user_password: params.dig(:user, :password),
        super_admin: true,
        subdomain: request.host,
        confirmed: true
      ).perform
    end
  end

  def onboarding_params
    params.permit(user: [:name, :company, :email])
  end

  def ensure_installation_onboarding
    redirect_to '/' unless ::Redis::Alfred.get(::Redis::Alfred::TEKOMI_INSTALLATION_ONBOARDING)
  end

  def acquire_onboarding_lock
    return false unless ::Redis::Alfred.get(::Redis::Alfred::TEKOMI_INSTALLATION_ONBOARDING)

    @onboarding_lock_token = SecureRandom.hex(16)
    ::Redis::Alfred.set(ONBOARDING_LOCK_KEY, @onboarding_lock_token, nx: true, ex: ONBOARDING_LOCK_TTL).present?
  end

  def release_onboarding_lock
    ::Redis::Alfred.delete_if_equals(ONBOARDING_LOCK_KEY, @onboarding_lock_token)
  end
end
