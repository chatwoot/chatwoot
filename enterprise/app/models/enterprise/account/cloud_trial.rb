module Enterprise::Account::CloudTrial
  # no_card: trialing without a payment method, so card-required features stay locked; card: trialing with a payment
  # method, charged when the trial ends; ended: the trial ran out without a card and the account is on the free plan.
  # A trial that converts drops trial_started_at, so a paid account has no trial state.
  def cloud_trial_state
    return if billing_provider != Account::DEFAULT_BILLING_PROVIDER || custom_attributes['trial_started_at'].blank?
    return custom_attributes['card_on_file'] ? 'card' : 'no_card' if custom_attributes['subscription_status'] == 'trialing'

    'ended' if custom_attributes['plan_name'] == Enterprise::Billing::PlanConfiguration.default_plan&.dig('name')
  end

  # A trial lasts until its first payment succeeds, so it includes a first payment that is past due.
  # A trial that ended without paying keeps trial_started_at to show it ended, but it is on the free plan and over.
  def in_cloud_trial?
    custom_attributes['trial_started_at'].present? && cloud_trial_state != 'ended'
  end
end
