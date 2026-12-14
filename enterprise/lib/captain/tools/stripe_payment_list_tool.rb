class Captain::Tools::StripePaymentListTool < Captain::Tools::StripeBaseTool
  description "List the customer's recent Stripe payments, with the amount, date, status and refunded amount of each. " \
              'It uses the email the customer verified in this conversation, so it takes no input. ' \
              'Keep any payment_id internal for tool calls only; never show raw Stripe IDs (such as ch_ or py_) to the customer, ' \
              'and refer to payments by their amount, date and description instead.'

  def read_only?
    true
  end

  private

  def stripe_result(session)
    include_id = session.settings.tool_enabled?(Captain::Stripe::Settings::REFUND_TOOL_ID)
    { payments: session.billing.payments(include_id: include_id) }.to_json
  end
end
