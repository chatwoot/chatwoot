class Enterprise::Billing::HandleStripeEventService
  include BillingHelper

  CLOUD_PLANS_CONFIG = 'CHATWOOT_CLOUD_PLANS'.freeze
  CAPTAIN_CLOUD_PLAN_LIMITS = 'CAPTAIN_CLOUD_PLAN_LIMITS'.freeze

  STARTUP_PLAN_FEATURES = Enterprise::Billing::ReconcilePlanFeaturesService::STARTUP_PLAN_FEATURES
  BUSINESS_PLAN_FEATURES = Enterprise::Billing::ReconcilePlanFeaturesService::BUSINESS_PLAN_FEATURES
  ENTERPRISE_PLAN_FEATURES = Enterprise::Billing::ReconcilePlanFeaturesService::ENTERPRISE_PLAN_FEATURES

  def perform(event:)
    @event = event
    log_event

    case @event.type
    when 'customer.subscription.updated'
      process_subscription_updated
    when 'customer.subscription.deleted'
      process_subscription_deleted
    when 'customer.updated'
      process_customer_updated
    when 'customer.subscription.trial_will_end'
      # Stripe also sends this when a trial is ended early, with the old trial end, so read the subscription as it is now.
      Enterprise::Billing::TrialService.new(account: account).notify_ending(subscription) if stripe_billed_account?
    else
      Rails.logger.debug { "Unhandled event type: #{event.type}" }
    end
  end

  private

  def log_event
    object = @event.data.object
    Rails.logger.info("Stripe event: id=#{@event.id} type=#{@event.type} customer=#{object['customer']} status=#{object['status']}")
  end

  def process_subscription_updated
    # skipping self hosted plan events
    return unless stripe_billed_account?

    # A cancelled subscription keeps emitting updates that still carry its old plan.
    # Acting on one re-applies that plan over the downgrade customer.subscription.deleted
    # just made, so the account keeps paid features it no longer pays for.
    return if subscription['status'] == 'canceled'

    plan = find_plan(subscription['plan']['product']) if subscription['plan'].present?

    # skipping self hosted plan events
    return if plan.blank?

    apply_subscription_and_track_activation(plan)
    broadcast_billing_updated
    # Tax can still be off if an earlier attempt failed or Stripe could not look up the location then.
    Enterprise::Billing::AutomaticTaxService.new(account: account).perform unless subscription['automatic_tax']['enabled']
  end

  # A trial converts on the update that clears trial_started_at. That can come after a failed first payment
  # (trialing, then past_due, then active), so the account's trial state decides it rather than the event.
  # The update and its tracking commit together, so if tracking fails Stripe's retry still finds the trial to convert.
  def apply_subscription_and_track_activation(plan)
    account.with_lock do
      in_trial = account.custom_attributes['trial_started_at'].present?
      apply_subscription(plan)
      trial_converted = in_trial && account.custom_attributes['trial_started_at'].blank?
      Enterprise::Billing::PlanActivationTrackingService.new(
        event: @event, account: account, trial_converted: trial_converted, subscription: subscription
      ).perform
    end
  end

  # Adding a card in the billing portal sets the customer's default payment method, which unlocks a trial's card-required
  # features. Read the customer as it is now, since events arrive out of order.
  def process_customer_updated
    return unless stripe_billed_account?

    if account.cloud_trial_state.present?
      Enterprise::Billing::TrialService.new(account: account).sync_card(Stripe::Customer.retrieve(stripe_customer_id))
      broadcast_billing_updated
    end
    Enterprise::Billing::AutomaticTaxService.new(account: account).perform
  end

  # Credits are settled by diffing the stored account against the current subscription, so the plan and
  # credit writes commit together: a failed delivery leaves the old state for its retry to diff again,
  # and concurrent deliveries can't both settle the same change.
  def apply_subscription(plan)
    # Stripe is read before taking the lock, so a slow call never holds it, but concurrent deliveries
    # can then reach the lock out of order.
    return if subscription_read.overtaken_on?(account)

    previous_usage = capture_previous_usage
    update_account_attributes(subscription, plan)
    Enterprise::Billing::ReconcilePlanFeaturesService.new(account: account).perform
    sync_subscription_credits(plan, previous_usage)
  end

  # A trial's credits are granted when a card is added. The plan's allowance starts when the trial converts, which after a
  # failed first payment is when that payment succeeds, whether or not the billing period moves then.
  def sync_subscription_credits(plan, previous_usage)
    return if subscription['status'] == 'trialing' || account.in_cloud_trial?

    if previous_usage[:in_trial] || billing_period_renewed?(previous_usage)
      adjust_captain_credits(previous_usage, new_plan_credits: get_plan_credits(plan['name'])[:responses])
      account.reset_response_usage
    # Compare with the stored plan, not the event: whichever event first applies a new plan settles its credits.
    elsif previous_usage[:plan_name] != plan['name']
      handle_plan_change_credits(plan, previous_usage)
    end
  end

  def capture_previous_usage
    {
      responses: account.custom_attributes['captain_responses_usage'].to_i,
      monthly: current_plan_credits[:responses],
      plan_name: account.custom_attributes['plan_name'],
      period_ends_on: account.custom_attributes['subscription_ends_on'],
      in_trial: account.in_cloud_trial?
    }
  end

  # Until a trial converts, the account holds only the trial's credits, even while its first payment is outstanding.
  def current_plan_credits
    return { responses: account.custom_attributes['trial_captain_responses'].to_i, documents: 0 } if account.in_cloud_trial?

    plan_name = account.custom_attributes['plan_name']
    plan_credits = get_plan_credits(plan_name) if plan_name.present?
    plan_credits || { responses: 0, documents: 0 }
  end

  def update_account_attributes(subscription, plan)
    # https://stripe.com/docs/api/subscriptions/object
    account.update(
      custom_attributes: account.custom_attributes.merge(
        'stripe_customer_id' => subscription.customer,
        'stripe_price_id' => subscription['plan']['id'],
        'stripe_product_id' => subscription['plan']['product'],
        'plan_name' => plan['name'],
        'subscribed_quantity' => subscription['quantity'],
        'subscription_status' => subscription['status'],
        'subscription_ends_on' => subscription_ends_on(subscription),
        'subscription_cancels_on' => subscription_cancels_on(subscription),
        'trial_ends_at' => trial_ends_at(subscription),
        'billing_currency' => billing_currency_for(subscription, plan)
      ).except(*converted_trial_attributes(plan)),
      internal_attributes: subscription_read.mark_applied(account.internal_attributes)
    )
  end

  # A trial that is active on a paid plan has converted, so a later move to the free plan must not read as an ended trial.
  def converted_trial_attributes(plan)
    return [] if subscription['status'] != 'active' || plan['name'] == Enterprise::Billing::PlanConfiguration.default_plan&.dig('name')

    %w[trial_started_at trial_captain_responses]
  end

  # Paid subscriptions define the currency; the free/default plan keeps the stored preference.
  def billing_currency_for(subscription, plan)
    return account.billing_currency if plan['name'] == Enterprise::Billing::PlanConfiguration.default_plan&.dig('name')

    Enterprise::Billing::Currencies.to_supported(subscription['plan']['currency'])
  end

  def process_subscription_deleted
    # skipping self hosted plan events
    return unless stripe_billed_account?

    previous_monthly_credits = current_plan_credits[:responses]
    return unless Enterprise::Billing::CreateStripeCustomerService.new(account: account).perform

    account.with_lock do
      previous_usage = { responses: account.custom_attributes['captain_responses_usage'].to_i, monthly: previous_monthly_credits }
      adjust_captain_credits(previous_usage, new_plan_credits: 0)
      account.reset_response_usage
    end
    broadcast_billing_updated
    # The new free subscription starts without tax, and upgrading it in the billing portal sends no customer update.
    Enterprise::Billing::AutomaticTaxService.new(account: account).perform
  end

  # Stripe returns the admin from the billing portal before this webhook lands, so push the
  # refreshed status to any dashboard already open instead of waiting for another reload.
  def broadcast_billing_updated
    ActionCableBroadcastJob.perform_later(["account_#{account.id}"], 'account.billing_updated', { account_id: account.id })
  end

  def adjust_captain_credits(previous_usage, new_plan_credits:)
    current_limits = account.limits || {}
    current_credits = current_limits['captain_responses'].to_i

    consumed_topup_credits = [previous_usage[:responses] - previous_usage[:monthly], 0].max
    updated_credits = [current_credits - consumed_topup_credits - previous_usage[:monthly] + new_plan_credits, 0].max

    Rails.logger.info("Updating captain credits for account #{account.id}: #{current_credits} -> #{updated_credits}")
    account.update!(limits: current_limits.merge('captain_responses' => updated_credits))
  end

  def handle_plan_change_credits(new_plan, previous_usage)
    current_limits = account.limits || {}
    current_credits = current_limits['captain_responses'].to_i

    previous_plan_credits = previous_usage[:monthly]
    new_plan_credits = get_plan_credits(new_plan['name'])[:responses]

    updated_credits = current_credits - previous_plan_credits + new_plan_credits

    account.update!(limits: current_limits.merge('captain_responses' => updated_credits))
  end

  def get_plan_credits(plan_name)
    config = InstallationConfig.find_by(name: CAPTAIN_CLOUD_PLAN_LIMITS).value
    config = JSON.parse(config) if config.is_a?(String)
    config[plan_name.downcase]&.symbolize_keys
  end

  # Stripe delivers events out of order and retries a failed one for days, so a payload can be older
  # than state already applied. Read the subscription as it is now, in the payload's API version.
  def subscription
    subscription_read.subscription
  end

  def subscription_read
    @subscription_read ||= Enterprise::Billing::StripeSubscriptionRead.new(
      subscription_id: event_subscription.id, stripe_version: @event.api_version
    )
  end

  def event_subscription
    @event.data.object
  end

  # Like the plan, a renewal is detected against the stored period, so whichever event first sees the
  # new period settles it with the old plan's allowance, even if that event isn't the renewal itself.
  def billing_period_renewed?(previous_usage)
    return false if previous_usage[:period_ends_on].blank?

    Time.zone.parse(previous_usage[:period_ends_on].to_s) != subscription_ends_on(subscription)
  end

  def account
    # A subscription never changes customer, so the payload finds the account without a Stripe read.
    @account ||= Account.where("custom_attributes->>'stripe_customer_id' = ?", stripe_customer_id).first
  end

  def stripe_customer_id
    @event.type == 'customer.updated' ? @event.data.object.id : event_subscription.customer
  end

  def stripe_billed_account?
    account&.billing_provider == Account::DEFAULT_BILLING_PROVIDER
  end

  def find_plan(product_id)
    Enterprise::Billing::PlanConfiguration.find_plan_by_product_id(product_id)
  end
end
