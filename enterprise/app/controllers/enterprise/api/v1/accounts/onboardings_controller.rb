module Enterprise::Api::V1::Accounts::OnboardingsController
  def update
    return render_could_not_create_error(I18n.t('errors.billing.invalid_currency')) if invalid_billing_currency?

    super
  end

  def help_center_generation
    @account = Current.account
    render json: help_center_generation_status
  end

  private

  # The currency is fixed once the Stripe customer exists, so the trial starts only after the admin has picked it here.
  def complete_account_details
    completing = current_step == self.class::STEP_ACCOUNT_DETAILS
    @account.custom_attributes['billing_currency'] = billing_currency_param if completing && billing_currency_param.present?
    super
    Enterprise::Billing::TrialService.new(account: @account).start if completing
  end

  def billing_currency_param
    Enterprise::Billing::Currencies.normalize(params[:billing_currency]) if Enterprise::Billing::Currencies.enabled?
  end

  def invalid_billing_currency?
    billing_currency_param.present? && !Enterprise::Billing::Currencies.supported?(billing_currency_param)
  end

  def create_onboarding_inboxes
    super
    create_help_center
  end

  def complete_inbox_setup
    # Drop the onboarding-only generation pointer; the OSS method's save! persists both deletions.
    @account.custom_attributes.delete('help_center_generation_id')
    super
  end

  def create_help_center
    return if website.blank?

    Onboarding::HelpCenterCreationService.new(@account, Current.user).perform
  end

  def website
    custom_attributes_params[:website]
  end

  def help_center_generation_status
    generation_id = help_center_generation_id
    return super if generation_id.blank?

    state = Onboarding::HelpCenterGenerationState.current(generation_id)

    {
      generation_id: generation_id,
      state: state,
      articles_count: articles_count,
      categories_count: categories_count
    }
  end

  def help_center_generation_id
    @account.custom_attributes['help_center_generation_id']
  end

  def articles_count
    onboarding_portal&.articles&.count || 0
  end

  def categories_count
    onboarding_portal&.categories&.count || 0
  end

  def onboarding_portal
    @onboarding_portal ||= @account.portals.first
  end
end
