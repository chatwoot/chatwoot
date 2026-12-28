module BillingHelper
  # A trialing subscription charges when its trial ends, so it counts as current alongside active ones.
  CURRENT_SUBSCRIPTION_STATUSES = %w[active trialing].freeze

  private

  # Without a status filter Stripe lists every subscription that isn't cancelled; keep the ones that are current.
  def current_subscriptions(stripe_customer_id)
    Stripe::Subscription.list(customer: stripe_customer_id, limit: 100).data.select do |subscription|
      CURRENT_SUBSCRIPTION_STATUSES.include?(subscription['status'])
    end
  end

  # Stripe keeps trial_end on a subscription after its trial is over, so only a trialing subscription has a trial end.
  def trial_ends_at(subscription)
    return if subscription['status'] != 'trialing' || subscription['trial_end'].blank?

    Time.zone.at(subscription['trial_end'])
  end

  def default_plan?(account)
    installation_config = InstallationConfig.find_by(name: 'CHATWOOT_CLOUD_PLANS')
    default_plan = installation_config&.value&.first

    # Return false if not plans are configured, so that no checks are enforced
    return false if default_plan.blank?

    account.custom_attributes['plan_name'].nil? || account.custom_attributes['plan_name'] == default_plan['name']
  end

  def conversations_this_month(account)
    account.conversations.where('created_at > ?', 30.days.ago).count
  end

  def non_web_inboxes(account)
    account.inboxes.where.not(channel_type: Channel::WebWidget.to_s).count
  end

  def agents(account)
    account.users.count
  end

  # current_period_end moved to the subscription item in newer Stripe API versions; read both.
  # Stripe objects don't respond to dig, so the items path is walked with [].
  def subscription_period_end(subscription)
    subscription['current_period_end'] || subscription['items']&.[]('data')&.first&.[]('current_period_end')
  end

  def subscription_ends_on(subscription)
    period_end = subscription_period_end(subscription)
    return if period_end.blank?

    Time.zone.at(period_end)
  end

  # Stripe schedules cancellations on cancel_at; older subscriptions only set cancel_at_period_end.
  def subscription_cancels_on(subscription)
    cancel_at = subscription['cancel_at']
    return Time.zone.at(cancel_at) if cancel_at.present?

    subscription_ends_on(subscription) if subscription['cancel_at_period_end']
  end
end
