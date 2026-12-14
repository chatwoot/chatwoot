# New Stripe-billed cloud accounts start a no-card trial of a paid plan. Stripe owns the trial clock and cancels the
# subscription at the end unless a payment method was added; the cancellation moves the account to the free plan.
# Until a card is on file, the account gets the plan's features except the ones in CARD_REQUIRED_FEATURES.
class Enterprise::Billing::TrialService
  class Error < StandardError; end

  ENABLED_CONFIG = 'CHATWOOT_CLOUD_TRIAL_ENABLED'.freeze
  TRIAL_DAYS = 15
  TRIAL_PLAN_NAME = 'Business'.freeze
  # Trials start on the free plan's seat count, so an ended trial needs no seat change; admins change seats in the billing portal.
  TRIAL_QUANTITY = 2
  # Captain responses granted once a card is added during the trial; the plan's full allowance comes with the first payment.
  TRIAL_CAPTAIN_RESPONSES = 300
  CARD_REQUIRED_FEATURES = %w[
    channel_email inbound_emails captain_integration captain_document_auto_sync captain_classifier custom_tools conversation_monitors
  ].freeze

  pattr_initialize [:account!]

  def self.enabled?
    ChatwootApp.chatwoot_cloud? && GlobalConfigService.load(ENABLED_CONFIG, 'false').to_s == 'true'
  end

  def self.trial_plan
    Enterprise::Billing::PlanConfiguration.plans.find { |plan| plan['name'] == TRIAL_PLAN_NAME } ||
      raise(Enterprise::Billing::PlanConfiguration::UnknownPlan, "Trial plan #{TRIAL_PLAN_NAME} is not configured")
  end

  def self.subscription_params(account)
    {
      items: [{ price: trial_price_id(account.billing_currency), quantity: TRIAL_QUANTITY }],
      trial_end: TRIAL_DAYS.days.from_now.to_i,
      trial_settings: { end_behavior: { missing_payment_method: 'cancel' } }
    }
  end

  # The row lock makes the check and the is_creating_customer claim atomic, so concurrent callers queue one job.
  # Billing setup locks in the currency, so while one still has to be picked the claim waits: the billing page's currency
  # choice sets up billing, and trial_pending makes it a trial.
  def start
    return unless self.class.enabled? && account.billing_provider == Account::DEFAULT_BILLING_PROVIDER

    claimed = account.with_lock do
      next false if account.custom_attributes.values_at('stripe_customer_id', 'is_creating_customer').any?(&:present?)

      set_up_now = !account.billing_currency_selection_required?
      claim = { 'trial_pending' => true }
      claim['is_creating_customer'] = true if set_up_now
      account.update!(custom_attributes: account.custom_attributes.merge(claim))
      set_up_now
    end
    Enterprise::CreateStripeCustomerJob.perform_later(account) if claimed
  end

  # The trial is billed in the currency the account picked, so unlike the free plan it never falls back to another currency's price.
  def self.trial_price_id(currency)
    code = Enterprise::Billing::Currencies.to_supported(currency)
    Array(Enterprise::Billing::PlanConfiguration.price_ids_by_currency(trial_plan)[code]).first ||
      raise(Enterprise::Billing::PlanConfiguration::UnknownPlan, "Trial plan #{TRIAL_PLAN_NAME} has no #{code} price")
  end

  # Stripe's hosted form saves the card as the customer's default payment method, which the customer.updated webhook syncs.
  def add_card_url
    raise Error, I18n.t('errors.billing.trial.not_eligible') if account.cloud_trial_state != 'no_card'

    Stripe::BillingPortal::Session.create(
      customer: account.custom_attributes['stripe_customer_id'],
      return_url: billing_url,
      flow_data: { type: 'payment_method_update', after_completion: { type: 'redirect', redirect: { return_url: billing_url } } }
    ).url
  end

  # Stripe sends trial_will_end three days before a trial ends; one reminder goes out per trial end date, since Stripe
  # can deliver an event more than once. Enqueueing inside the lock rolls the marker back if it fails, so a retry still sends it.
  # A trial that has already ended gets no reminder.
  def notify_ending(trialing_subscription)
    return if trialing_subscription['status'] != 'trialing'

    account.with_lock do
      next if account.custom_attributes['trial_ending_notified_for'] == trialing_subscription['trial_end']

      account.update!(custom_attributes: account.custom_attributes.merge('trial_ending_notified_for' => trialing_subscription['trial_end']))
      AdministratorNotifications::AccountNotificationMailer.with(account: account).trial_ending(ending_notice(trialing_subscription)).deliver_later
    end
  end

  # Stripe charges the customer's default payment method when the trial ends, so that is what counts as a card on file.
  def sync_card(customer)
    card_on_file = customer['invoice_settings']&.[]('default_payment_method').present? || customer['default_source'].present?

    account.with_lock do
      grant_credits = card_on_file && account.custom_attributes['subscription_status'] == 'trialing' &&
                      account.custom_attributes['trial_captain_responses'].blank?
      account.update!(custom_attributes: card_attributes(card_on_file, grant_credits), limits: card_limits(grant_credits))
      Enterprise::Billing::ReconcilePlanFeaturesService.new(account: account).perform
    end
  end

  private

  def ending_notice(trialing_subscription)
    {
      'account_name' => account.name,
      'trial_end' => trialing_subscription['trial_end'],
      'has_card' => account.custom_attributes['card_on_file'].present?,
      'cancelled' => trialing_subscription['cancel_at'].present? || trialing_subscription['cancel_at_period_end'].present?,
      'plan_name' => account.custom_attributes['plan_name'],
      'free_plan_name' => Enterprise::Billing::PlanConfiguration.default_plan&.dig('name')
    }
  end

  def billing_url
    "#{ENV.fetch('FRONTEND_URL')}/app/accounts/#{account.id}/settings/billing"
  end

  def card_attributes(card_on_file, grant_credits)
    attributes = account.custom_attributes.merge('card_on_file' => card_on_file)
    attributes['trial_captain_responses'] = TRIAL_CAPTAIN_RESPONSES if grant_credits
    attributes
  end

  def card_limits(grant_credits)
    limits = account.limits || {}
    return limits unless grant_credits

    limits.merge('captain_responses' => limits['captain_responses'].to_i + TRIAL_CAPTAIN_RESPONSES)
  end
end
