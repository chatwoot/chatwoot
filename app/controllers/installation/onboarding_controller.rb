class Installation::OnboardingController < ApplicationController
  helper SuperAdmin::BrandingHelper
  before_action :ensure_installation_onboarding

  def index; end

  def create
    begin
      # First-run setup of the installation (one account, bounded by the license limits).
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
    rescue StandardError => e
      redirect_to '/', flash: { error: e.message } and return
    end
    ::Redis::Alfred.delete(::Redis::Alfred::TEKOMI_INSTALLATION_ONBOARDING)
    redirect_to '/'
  end

  private

  def onboarding_params
    params.permit(user: [:name, :company, :email])
  end

  def ensure_installation_onboarding
    redirect_to '/' unless ::Redis::Alfred.get(::Redis::Alfred::TEKOMI_INSTALLATION_ONBOARDING)
  end
end
