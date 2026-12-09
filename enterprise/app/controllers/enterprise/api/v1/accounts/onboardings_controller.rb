module Enterprise::Api::V1::Accounts::OnboardingsController
  def help_center_generation
    @account = Current.account
    render json: help_center_generation_status
  end

  private

  # The trial starts last, since the inbox and help center setup rewrites custom_attributes from memory and would undo the
  # billing job's writes. It still starts if that setup fails, because a retry can't return here once the step is saved.
  def complete_account_details
    if current_step == self.class::STEP_ACCOUNT_DETAILS && @account.billing_provider == 'stripe' && billing_currency_param.present?
      @account.custom_attributes['billing_currency'] = billing_currency_param
    end
    super
  ensure
    Enterprise::Billing::TrialService.new(account: @account).start if @account_details_saved
  end

  def move_to_step(step)
    super
    @account_details_saved = true if step == self.class::STEP_INBOX_SETUP
  end

  def billing_currency_param
    Enterprise::Billing::Currencies.normalize(params[:billing_currency]) if Enterprise::Billing::Currencies.enabled?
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
