class Enterprise::Billing::CreateStripeCustomerService
  include BillingHelper

  # Starts a trial when the account claimed one (trial_pending, kept until setup succeeds so a retry still gets it, and
  # until the currency is picked when the claim had to wait for it). Otherwise this sets up the free plan.
  pattr_initialize [:account!]

  DEFAULT_QUANTITY = 2

  def perform
    active_sub = active_subscription
    if active_sub && !default_plan_subscription?(active_sub)
      # A paid or trial plan is already set up; a retry after its features failed to apply still applies them.
      reconcile_features
      return false
    end

    customer_id = prepare_customer_id
    starts_trial = start_trial? && active_sub.nil?
    subscription = active_sub || create_subscription(customer_id)
    save_subscription(customer_id, subscription, starts_trial: starts_trial)
    reconcile_features
    cancel_if_marked_for_deletion
    true
  end

  private

  # Stripe is called before taking the lock, so the row is read again here: a write made meanwhile, such as a deletion
  # request, is kept.
  def save_subscription(customer_id, subscription, starts_trial:)
    account.with_lock do
      custom_attributes = build_custom_attributes(customer_id, subscription)
      if starts_trial
        custom_attributes['trial_started_at'] = Time.current
        custom_attributes['card_on_file'] = false
      end
      custom_attributes.except!('is_creating_customer', 'trial_pending')
      account.update!(custom_attributes: custom_attributes, limits: limits_for(subscription))
    end
  end

  def reconcile_features
    Enterprise::Billing::ReconcilePlanFeaturesService.new(account: account).perform
  end

  # A deletion requested while setup waited on Stripe found no subscription to cancel, so the one just set up is cancelled here.
  def cancel_if_marked_for_deletion
    return if account.custom_attributes['marked_for_deletion_at'].blank?

    Enterprise::Billing::CancelCloudSubscriptionsService.new(account: account).perform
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

    Stripe::Subscription.create(
      customer: customer_id, items: [{ price: price_id, quantity: default_quantity }], **returning_customer_tax(customer_id)
    )
  end

  # A customer moved back to the free plan after a cancellation may already have a location Stripe recognizes, and no
  # customer update arrives when they upgrade this subscription in the billing portal, so tax is turned on from the start.
  def returning_customer_tax(customer_id)
    return {} if account.custom_attributes['stripe_customer_id'].blank?

    customer = Enterprise::Billing::AutomaticTaxService.retrieve_customer(customer_id)
    return {} unless Enterprise::Billing::AutomaticTaxService.new(customer: customer).enabled?

    { automatic_tax: { enabled: true } }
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
