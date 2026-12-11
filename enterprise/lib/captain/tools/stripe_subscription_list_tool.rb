class Captain::Tools::StripeSubscriptionListTool < Captain::Tools::StripeBaseTool
  description "List the customer's Stripe subscriptions, with the status, plan, price and renewal date of each. " \
              'It uses the email the customer verified in this conversation, so it takes no input.'

  def read_only?
    true
  end

  private

  def stripe_result(session)
    { subscriptions: session.billing.subscriptions }.to_json
  end
end
