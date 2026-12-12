# Refunds one payment of the verified customer, in full. In the website widget the tool only shows buttons, and the
# customer's tap on the confirm button sends the refund (Captain::Stripe::RefundPromptJob). Other channels cannot show
# buttons, so there the tool sends the refund itself after the customer confirmed in text.
class Captain::Tools::StripeRefundPaymentTool < Captain::Tools::StripeBaseTool
  PAYMENT_NEEDED = 'Ask the customer which payment they want refunded, then call this tool with its payment_id. ' \
                   'Nothing was sent to Stripe.'.freeze
  NOTHING_TO_REFUND = 'None of the recent payments of this customer can be refunded here under the refund rules. Nothing ' \
                      'was sent to Stripe. Tell the customer, and offer to connect them with a support agent.'.freeze
  BUTTONS_SHOWN = 'The customer now sees buttons to choose and confirm the refund. No refund has been made yet. The refund ' \
                  'is made only when the customer taps the confirm button, and they are told the result there. Reply with ' \
                  'one short sentence that asks them to use the buttons. Do not say that a refund was made.'.freeze

  description 'Refund one Stripe payment of the customer in full. Call it as soon as the customer asks for a refund, ' \
              'before you list payments or ask which one. Pass the payment_id only when the customer already said which ' \
              'payment they mean, and leave it out otherwise. The result tells you what to do next. Do not ask the ' \
              'customer for a payment ID. The refund rules are checked for you. A refusal means no refund was made.'
  parameter :payment_id, type: 'string', required: false,
                         description: 'The payment_id of the payment, exactly as the payment list returned it'

  private

  def disabled_message
    Captain::Stripe::Refund::REFUNDS_OFF
  end

  def stripe_result(session, payment_id: nil)
    limits = session.settings.refund_limits
    return Captain::Stripe::Refund::REFUNDS_OFF unless limits
    return show_buttons(session, limits, payment_id.presence) if Captain::Stripe::RefundPrompt.supported?(session.conversation)
    return PAYMENT_NEEDED if payment_id.blank?

    Captain::Stripe::Refund.new(session: session, assistant: @assistant).perform(payment_id).message
  end

  def show_buttons(session, limits, payment_id)
    charges = payment_id ? [refundable_payment(session, limits, payment_id)] : session.billing.refundable_payments(limits)
    return charges.first if charges.first.is_a?(String)
    return NOTHING_TO_REFUND if charges.empty?

    Captain::Stripe::RefundPrompt.new(conversation: session.conversation, assistant: @assistant).ask(charges)
    BUTTONS_SHOWN
  end

  # The payment when the rules allow a refund, or the result of a refund that was already requested for it
  def refundable_payment(session, limits, payment_id)
    return Captain::Stripe::Billing::NOT_OWNED unless Captain::Stripe::Refund::PAYMENT_ID.match?(payment_id)

    marker = Captain::Stripe::Refund.marker(session.conversation, payment_id)
    return marker.earlier_result || Captain::Stripe::Refund::REQUEST_PENDING if marker.taken?

    charge = session.billing.owned_payment(payment_id)
    Captain::Stripe::RefundRules.new(limits: limits, charge: charge, billing: session.billing).check!
    charge
  end
end
