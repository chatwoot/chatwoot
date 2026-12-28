# Refunds one payment of the verified customer, in full. The tool never refunds on its first call. In the website
# widget it shows buttons, and the customer's tap on the confirm button sends the refund (Captain::Stripe::RefundPromptJob).
# On other channels it posts a numbered list and then a confirmation in text (Captain::Stripe::RefundTextPrompt), and it
# refunds only on a later call, after the customer answered that confirmation.
class Captain::Tools::StripeRefundPaymentTool < Captain::Tools::StripeBaseTool
  NOTHING_TO_REFUND = 'None of the recent payments of this customer can be refunded here under the refund rules. Nothing ' \
                      'was sent to Stripe. Tell the customer, and offer to connect them with a support agent.'.freeze
  BUTTONS_SHOWN = 'The customer now sees buttons to choose and confirm the refund, and that is the reply for this turn. No ' \
                  'refund has been made yet. The refund is made only when the customer taps the confirm button, and they are ' \
                  'told the result there. Do not say that a refund was made.'.freeze
  LIST_SHOWN = 'The customer now sees a numbered list of the payments that can be refunded, and that is the reply for this ' \
               'turn. No refund has been made. When the customer answers, call this tool again with choice set to the ' \
               'number of the line they mean.'.freeze
  CONFIRMATION_SHOWN = 'The customer was asked to confirm the refund of one payment, and that is the reply for this turn. No ' \
                       'refund has been made. When the customer answers with a clear yes, call this tool again with ' \
                       'confirmed set to true. If they say it is the wrong payment, call it again without confirmed. For ' \
                       'any other answer, do not call it.'.freeze
  AWAITING_ANSWER = 'The customer has not answered the confirmation yet, so no refund has been made. Wait for their ' \
                    'answer.'.freeze
  NOT_CONFIRMED = 'The customer did not reply with a clear yes to confirm the refund, so nothing was sent to Stripe. ' \
                  'Do not retry the refund unless the customer asks again and explicitly replies yes.'.freeze
  NONE_CHOSEN = 'The customer chose none of the listed payments. No refund has been made. Ask how you can help, or offer ' \
                'to connect them with a support agent.'.freeze

  description 'Refund one Stripe payment of the customer in full. Call it as soon as the customer asks for a refund, ' \
              'before you list payments or ask which one. The tool asks the customer which payment they mean and asks ' \
              'them to confirm, and its result tells you what to do next. Do not ask the customer for a payment ID. The ' \
              'refund rules are checked for you. A refusal means no refund was made.'
  parameter :payment_id, type: 'string', required: false,
                         description: 'The payment_id of the payment, exactly as the payment list returned it. Pass it only ' \
                                      'when the customer already said which payment they mean.'
  parameter :choice, type: 'integer', required: false,
                     description: 'The number of the line the customer chose from the numbered list this tool showed them'
  parameter :confirmed, type: 'boolean', required: false,
                        description: 'True only when the customer clearly said yes to the confirmation this tool asked'

  private

  def disabled_message
    Captain::Stripe::Refund::REFUNDS_OFF
  end

  def stripe_result(session, payment_id: nil, choice: nil, confirmed: nil)
    limits = session.settings.refund_limits
    return Captain::Stripe::Refund::REFUNDS_OFF unless limits
    return show_buttons(session, limits, payment_id.presence) if Captain::Stripe::RefundPrompt.supported?(session.conversation)

    ask_in_text(session, limits, payment_id: payment_id.presence, choice: choice, confirmed: confirmed == true)
  end

  def show_buttons(session, limits, payment_id)
    prompt = Captain::Stripe::RefundPrompt.new(conversation: session.conversation, assistant: @assistant)
    return confirm_with_buttons(session, limits, prompt, payment_id) if payment_id

    charges = session.billing.refundable_payments(limits)
    return NOTHING_TO_REFUND if charges.empty?

    prompt.ask(charges)
    BUTTONS_SHOWN
  end

  def confirm_with_buttons(session, limits, prompt, payment_id)
    charge = refundable_payment(session, limits, payment_id)
    return charge if charge.is_a?(String)

    prompt.confirm(charge)
    BUTTONS_SHOWN
  end

  def ask_in_text(session, limits, payment_id:, choice:, confirmed:)
    prompt = Captain::Stripe::RefundTextPrompt.new(conversation: session.conversation, assistant: @assistant)
    payment_id ||= prompt.chosen(choice)
    return none_chosen(prompt) if payment_id == Captain::Stripe::RefundTextPrompt::NONE

    payment_id ||= prompt.pending_payment_id if confirmed
    return list_in_text(session, limits, prompt) unless payment_id

    confirm_or_refund(session, limits, prompt, payment_id, confirmed)
  end

  def none_chosen(prompt)
    prompt.cancel_confirmation
    NONE_CHOSEN
  end

  # The refund goes out only when a confirmation was asked for this payment, the customer wrote an explicit yes after
  # it, and the model passed confirmed: true. If the refundable amount changed in the meantime, ask to confirm again.
  def confirm_or_refund(session, limits, prompt, payment_id, confirmed)
    answer = prompt.confirmation(payment_id, consume: confirmed)
    return AWAITING_ANSWER if answer == Captain::Stripe::RefundTextPrompt::WAITING
    return NOT_CONFIRMED if answer == Captain::Stripe::RefundTextPrompt::NOT_CONFIRMED
    return ask_to_confirm(session, limits, prompt, payment_id) unless confirmed && answer

    Rails.logger.info("[Captain::Stripe] refund confirmed in text for conversation #{session.conversation.id}")
    Captain::Stripe::Refund.new(session: session, assistant: @assistant).perform(
      payment_id,
      expected_amount: answer.amount,
      expected_currency: answer.currency,
      authorizing_message_id: answer.reply_message_id
    ).message
  rescue Captain::Stripe::Refund::AmountChanged => e
    prompt.confirm(e.charge, changed: true)
    CONFIRMATION_SHOWN
  end

  def list_in_text(session, limits, prompt)
    charges = session.billing.refundable_payments(limits)
    return NOTHING_TO_REFUND if charges.empty?

    prompt.list(charges)
    LIST_SHOWN
  end

  def ask_to_confirm(session, limits, prompt, payment_id)
    charge = refundable_payment(session, limits, payment_id)
    return charge if charge.is_a?(String)

    prompt.confirm(charge)
    CONFIRMATION_SHOWN
  end

  # The payment when the rules allow a refund, or the result of a refund that was already requested for it
  def refundable_payment(session, limits, payment_id)
    return Captain::Stripe::Billing::NOT_OWNED unless payment_id.is_a?(String) && Captain::Stripe::Refund::PAYMENT_ID.match?(payment_id)

    marker = Captain::Stripe::Refund.marker(session.conversation, payment_id)
    return marker.earlier_result || Captain::Stripe::Refund::REQUEST_PENDING if marker.taken?

    charge = session.billing.owned_payment(payment_id)
    Captain::Stripe::RefundRules.new(limits: limits, charge: charge, billing: session.billing).check!
    charge
  end
end
