class Captain::Tools::StripePaymentListTool < Captain::Tools::StripeBaseTool
  description "List the customer's recent Stripe payments, with the amount, date, status and refunded amount of each. " \
              'It uses the email the customer verified in this conversation, so it takes no input.'

  def read_only?
    true
  end

  private

  def stripe_result(session)
    { payments: session.billing.payments }.to_json
  end
end
