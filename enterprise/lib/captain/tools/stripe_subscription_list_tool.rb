class Captain::Tools::StripeSubscriptionListTool < Captain::Tools::StripeBaseTool
  description "List the customer's Stripe subscriptions, with the status, plan, price and renewal date of each. " \
              'It uses the email the customer verified in this conversation, so it takes no input.'

  def read_only?
    true
  end

  private

  def stripe_result(session)
    result = session.billing.subscriptions
    payload = { subscriptions: result[:subscriptions], has_more: result[:has_more] }
    if result[:has_more] || result[:subscriptions].any? { |subscription| subscription[:items_truncated] }
      payload[:note] = 'Only a subset of subscriptions or subscription items is shown. Do not claim no other subscriptions or items exist.'
    end
    payload.to_json
  end
end
