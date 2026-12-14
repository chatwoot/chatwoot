# Refunds one payment of the verified customer, in full. The order matters: the marker is taken before the rules are
# checked, the rules are checked in code against Stripe's own data, and only then is the refund sent.
class Captain::Tools::StripeRefundPaymentTool < Captain::Tools::StripeBaseTool
  ACTION = 'refund'.freeze
  PAYMENT_ID = /\A(ch|py)_[A-Za-z0-9]{1,250}\z/
  REFUNDS_OFF = 'Refunds are turned off here. Nothing was sent to Stripe. Tell the customer you cannot make ' \
                'refunds here, and offer to connect them with a support agent.'.freeze
  REQUEST_PENDING = 'A refund for this payment was already requested in this conversation, and its result is not known yet. ' \
                    'It may not have completed. Do not tell the customer it was refunded, and do not call this tool again ' \
                    'for it. Offer to connect the customer with a support agent.'.freeze
  REFUND_IN_PROGRESS = 'Another refund for this customer is being processed right now. Nothing was sent to Stripe for this ' \
                       'payment. Offer to connect the customer with a support agent.'.freeze
  REJECTED = 'Stripe did not accept the refund, so nothing changed. Do not try this payment again. ' \
             'Offer to connect the customer with a support agent.'.freeze
  # Stripe answers these before it changes anything
  REJECTIONS = [::Stripe::InvalidRequestError, ::Stripe::CardError, ::Stripe::PermissionError,
                ::Stripe::IdempotencyError, ::Stripe::RateLimitError].freeze

  description 'Refund one Stripe payment of the customer in full. Call it only after the customer asked for a refund of ' \
              'that payment and confirmed it by its amount and date. Do not ask the customer for a payment ID. ' \
              'The refund rules are checked for you. A refusal means no refund was made.'
  parameter :payment_id, type: 'string', description: 'The payment_id of the payment, exactly as the payment list returned it'

  private

  def disabled_message
    REFUNDS_OFF
  end

  def stripe_result(session, payment_id:)
    limits = session.settings.refund_limits
    return REFUNDS_OFF unless limits
    return Captain::Stripe::Billing::NOT_OWNED unless PAYMENT_ID.match?(payment_id.to_s)

    marker = Captain::Stripe::RequestMarker.new(conversation_id: session.conversation.id, action: ACTION, object_id: payment_id)
    return marker.earlier_result || REQUEST_PENDING unless marker.take

    refund = refund_once(session, limits, payment_id, marker)
    return refund if refund.is_a?(String)

    record_refund(session, marker, refund)
  end

  # Nothing is sent until the rules pass, so any error before that releases the marker and a later call checks again.
  # Once the request is sent, only an answer from Stripe that it changed nothing releases the marker.
  def refund_once(session, limits, payment_id, marker)
    sent = false
    with_customer_lock(session) do
      charge, amount = verify_refund!(session, limits, payment_id)
      sent = true
      create_refund(session, charge, amount)
    end
  rescue ::Stripe::AuthenticationError
    marker.release
    raise
  rescue *REJECTIONS => e
    marker.release
    raise unless sent

    log_stripe_failure(e)
    REJECTED
  rescue StandardError
    # After the request went out, a timeout or a server error leaves the result unknown, so the marker stays
    return REQUEST_PENDING if sent

    marker.release
    raise
  end

  def verify_refund!(session, limits, payment_id)
    charge = session.billing.owned_payment(payment_id)
    amount = Captain::Stripe::RefundRules.new(limits: limits, charge: charge, billing: session.billing).check!
    Rails.logger.info("[Captain::Stripe] refund rules passed for #{charge.id} in conversation #{session.conversation.id}, sending the refund")
    [charge, amount]
  end

  def create_refund(session, charge, amount)
    ::Stripe::Refund.create(
      { charge: charge.id, amount: amount, reason: 'requested_by_customer',
        metadata: { chatwoot_account_id: session.conversation.account_id, chatwoot_conversation_id: session.conversation.display_id } },
      session.options.merge(idempotency_key: idempotency_key(session, charge))
    )
  end

  # The same conversation asking again for the same payment in the same state gets Stripe's first answer back
  def idempotency_key(session, charge)
    Digest::SHA256.hexdigest("chatwoot-captain-refund:#{session.conversation.id}:#{charge.id}:#{charge.amount_refunded}")
  end

  # Two conversations of one customer could both pass the refund count before either refund exists in Stripe
  def with_customer_lock(session)
    email = session.verified_email.strip.downcase
    key = format(::Redis::RedisKeys::CAPTAIN_STRIPE_REFUND_LOCK, account_id: session.conversation.account_id,
                                                                 email_digest: Digest::SHA256.hexdigest(email))
    token = SecureRandom.hex(8)
    unless ::Redis::Alfred.set(key, token, nx: true, ex: Captain::Stripe::RequestMarker::PENDING_TTL.to_i)
      raise Captain::Stripe::Refused, REFUND_IN_PROGRESS
    end

    begin
      yield
    ensure
      ::Redis::Alfred.delete_if_equals(key, token)
    end
  end

  def record_refund(session, marker, refund)
    amount = Captain::Stripe::Money.format(refund.amount, refund.currency)
    result = "Refunded #{amount} for payment #{refund.charge}. Stripe refund ID: #{refund.id}, status: #{refund.status}. " \
             'The money usually reaches the customer in 5 to 10 business days.'
    finish_marker(session, marker, result)
    add_refund_note(session.conversation, refund, amount)
    result
  end

  def finish_marker(session, marker, result)
    marker.finish(result)
  rescue StandardError => e
    Rails.logger.error("[Captain::Stripe] refund marker update failed for conversation #{session.conversation.id}: #{e.class} - #{e.message}")
  end

  # Agents see the refund even when Captain's reply is discarded or an agent took the conversation.
  # Stripe already made the refund, so a failure here is logged and the model still gets the result.
  def add_refund_note(conversation, refund, amount)
    conversation.messages.create!(
      account: conversation.account, inbox: conversation.inbox, sender: @assistant, message_type: :outgoing, private: true,
      content: I18n.t('captain.stripe.refund_note', amount: amount, payment_id: refund.charge, refund_id: refund.id, status: refund.status)
    )
  rescue StandardError => e
    Rails.logger.error("[Captain::Stripe] refund note failed for conversation #{conversation.id}: #{e.class} - #{e.message}")
  end
end
