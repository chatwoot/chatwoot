class Captain::Tools::StripePaymentListTool < Captain::Tools::StripeBaseTool
  description "List the customer's recent Stripe payments, with the amount, date, status and refunded amount of each. " \
              'It uses the email the customer verified in this conversation, so it takes no input. ' \
              'Refer to payments by their amount, date and description.'

  def read_only?
    true
  end

  private

  # Refund prompts resolve payments server-side, so raw Stripe charge IDs never need to reach the model or customer.
  def stripe_result(session)
    { payments: session.billing.payments(include_id: false) }.to_json
  end
end
