class Enterprise::Billing::CreateStripeCustomerService
  include BillingHelper

  # Starts a trial when the account's first administrator claimed one (trial_pending, kept until setup succeeds so a
  # retry still gets it). Otherwise this sets up the free plan.
  pattr_initialize [:account!]

  DEFAULT_QUANTITY = 2

  def perform
    active_sub = active_subscription
    return false if active_sub && !default_plan_subscription?(active_sub)

    customer_id = prepare_customer_id
    subscription = active_sub || create_subscription(customer_id)
    trial_started = start_trial? && active_sub.nil?
    # Stripe is called outside the lock, and the write merges into the account as it is now, so what onboarding
    # saves meanwhile (its step, the help center generation) survives.
    account.with_lock do
      account.update!(custom_attributes: billing_attributes(customer_id, subscription, trial_started), limits: limits_for(subscription))
    end
    Enterprise::Billing::ReconcilePlanFeaturesService.new(account: account).perform
    true
  end

  private

  def billing_attributes(customer_id, subscription, trial_started)
    attributes = build_custom_attributes(customer_id, subscription)
    if trial_started
      attributes['trial_started_at'] = Time.current
      attributes['card_on_file'] = false
    end
    attributes.except('is_creating_customer', 'trial_pending')
  end

  # A trial has no Captain credits until a card is added; without an explicit limit the plan's allowance would apply.
  def limits_for(subscription)
    return account.limits if subscription['status'] != 'trialing'

    (account.limits || {}).merge('captain_responses' => 0)
  end

  def start_trial?
    account.custom_attributes['trial_pending'].present?
  end

  def create_subscription(customer_id)
    return Stripe::Subscription.create(Enterprise::Billing::TrialService.subscription_params(account).merge(customer: customer_id)) if start_trial?

    Stripe::Subscription.create(customer: customer_id, items: [{ price: price_id, quantity: default_quantity }])
  end

  def prepare_customer_id
    customer_id = account.custom_attributes['stripe_customer_id']
    customer_id = Stripe::Customer.create(customer_params).id if customer_id.blank?
    customer_id
  end

  # Only currencies that need a country override (e.g. BRL/PIX) set address/locale; usd keeps Stripe defaults.
  def customer_params
    params = { name: account.name, email: billing_email }
    country = Enterprise::Billing::Currencies.country_for(account.billing_currency)
    return params if country.blank?

    params.merge(
      address: { country: country },
      preferred_locales: [Enterprise::Billing::Currencies.preferred_locale_for(account.billing_currency)]
    )
  end

  def default_quantity
    default_plan['default_quantity'] || DEFAULT_QUANTITY
  end

  def billing_email
    account.administrators.first.email
  end

  def default_plan
    @default_plan ||= Enterprise::Billing::PlanConfiguration.default_plan
  end

  def price_id
    Enterprise::Billing::PlanConfiguration.price_id_for(default_plan, account.billing_currency)
  end

  # A trialing subscription is the account's current plan too, so setting up billing again must not add a free one beside it.
  def active_subscription
    stripe_customer_id = account.custom_attributes['stripe_customer_id']
    return nil if stripe_customer_id.blank?

    current_subscriptions(stripe_customer_id).first
  end

  def default_plan_subscription?(subscription)
    Enterprise::Billing::PlanConfiguration.plan_contains_product_id?(default_plan, subscription['plan']['product'])
  end

  def build_custom_attributes(customer_id, subscription)
    (account.custom_attributes || {}).merge(
      'stripe_customer_id' => customer_id,
      'stripe_price_id' => subscription['plan']['id'],
      'stripe_product_id' => subscription['plan']['product'],
      'plan_name' => plan_for(subscription)['name'],
      'subscribed_quantity' => subscription['quantity'],
      'subscription_status' => subscription['status'],
      'subscription_ends_on' => subscription_ends_on(subscription),
      'subscription_cancels_on' => subscription_cancels_on(subscription),
      'trial_ends_at' => trial_ends_at(subscription),
      'billing_currency' => billing_currency_for(subscription)
    )
  end

  def plan_for(subscription)
    Enterprise::Billing::PlanConfiguration.find_plan_by_product_id(subscription['plan']['product']) || default_plan
  end

  # Persist the currency Stripe actually billed, read straight from the price; the
  # requested currency may lack a configured price and fall back to usd.
  def billing_currency_for(subscription)
    Enterprise::Billing::Currencies.to_supported(subscription['plan']['currency'])
  end
end
