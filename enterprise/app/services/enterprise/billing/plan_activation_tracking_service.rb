# Records a cloud plan activation for marketing conversion tracking. A plan change is read from the event's own payload, so
# a retried or late event records the activation it describes. Whether a trial converted comes from the caller, which knows
# the account's trial state; the event alone can't tell after a failed first payment. A conversion is read from the current
# subscription, since the event that reveals it can be a late one that still describes the trial.
class Enterprise::Billing::PlanActivationTrackingService
  pattr_initialize [:event!, :account!, :trial_converted!, :subscription!]

  def perform
    return unless plan_activated?

    Internal::Accounts::CloudPlanActivationConversionService.new(
      account: account,
      previous_plan_name: activation_previous_plan_name,
      current_plan_name: find_plan(activated_plan['product'])&.dig('name'),
      activated_at: activated_at,
      conversion_value: conversion_value,
      currency_code: activated_plan['currency'].upcase
    ).perform
  end

  private

  # A trial unlocks its plan before any payment, so it counts as an activation when it converts, not when the plan is picked.
  # The conversion comes from the account, so it counts even when a late event still says trialing.
  def plan_activated?
    return true if trial_converted
    return false if event_subscription['status'] == 'trialing'

    plan_changed?
  end

  def plan_changed?
    return false if previous_attributes['plan'].blank?

    previous_attributes.dig('plan', 'id') != event_subscription['plan']['id']
  end

  # A converted trial was on no paid plan before, so it is recorded as an activation from the free plan.
  def activation_previous_plan_name
    return Enterprise::Billing::PlanConfiguration.default_plan&.dig('name') if trial_converted

    previous_plan = previous_attributes['plan']
    find_plan(previous_plan['product'])&.dig('name') if previous_plan.present?
  end

  def activated_subscription
    trial_converted ? subscription : event_subscription
  end

  def activated_plan
    activated_subscription['plan']
  end

  # A trial converts no earlier than its end, which a late event from during the trial predates.
  def activated_at
    return Time.zone.at(event.created) unless trial_converted

    Time.zone.at([event.created, subscription['trial_end'].to_i].max)
  end

  def conversion_value
    ((activated_plan['amount'] || activated_plan['amount_decimal']).to_d * activated_subscription['quantity'].to_i / 100).to_f
  end

  def find_plan(product_id)
    Enterprise::Billing::PlanConfiguration.find_plan_by_product_id(product_id)
  end

  def event_subscription
    event.data.object
  end

  def previous_attributes
    @previous_attributes ||= JSON.parse((event.data.previous_attributes || {}).to_json)
  end
end
