# Refunds one payment of the verified customer, in full. The order matters: the marker is taken before the rules are
# checked, the rules are checked in code against Stripe's own data, and only then is the refund sent.
class Captain::Stripe::Refund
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
  STALE_AUTHORIZATION = 'The conversation or Stripe refund settings changed before the refund was sent. ' \
                        'Nothing was sent to Stripe. Offer to connect the customer with a support agent.'.freeze
  # Stripe answers these before it changes anything
  REJECTIONS = [::Stripe::InvalidRequestError, ::Stripe::CardError, ::Stripe::PermissionError,
                ::Stripe::IdempotencyError, ::Stripe::RateLimitError].freeze

  class AmountChanged < StandardError
    attr_reader :charge

    def initialize(charge)
      @charge = charge
      super('Refundable amount or currency changed after confirmation')
    end
  end

  Result = Struct.new(:message, :refund) do
    def refunded?
      refund.present? && refund.status == 'succeeded'
    end
  end

  def initialize(session:, assistant:)
    @session = session
    @assistant = assistant
  end

  def self.marker(conversation, payment_id)
    Captain::Stripe::RequestMarker.new(conversation_id: conversation.id, action: ACTION, object_id: payment_id)
  end

  # A Result whose message is written for the model. Its refund is set only when this call sent a refund to Stripe.
  def perform(payment_id, expected_amount: nil, expected_currency: nil, authorizing_message_id: nil)
    limits = @session.settings.refund_limits
    raise Captain::Stripe::Refused, REFUNDS_OFF unless limits
    raise Captain::Stripe::Refused, Captain::Stripe::Billing::NOT_OWNED unless PAYMENT_ID.match?(payment_id.to_s)

    marker = self.class.marker(@session.conversation, payment_id)
    return Result.new(marker.earlier_result || REQUEST_PENDING) unless marker.take

    authorization = Captain::Stripe::RefundAuthorization.new(session: @session, authorizing_message_id: authorizing_message_id)
    expected = { amount: expected_amount, currency: expected_currency }
    refund = refund_once(limits, payment_id, marker, expected: expected, authorization: authorization)
    return Result.new(refund) if refund.is_a?(String)

    Result.new(record_refund(marker, refund), refund)
  end

  private

  # Nothing is sent until the rules pass, so any error before that releases the marker and a later call checks again.
  # Once the request is sent, only an answer from Stripe that it changed nothing releases the marker.
  def refund_once(limits, payment_id, marker, expected:, authorization:)
    sent = false
    with_customer_lock do
      charge, amount = verify_refund!(limits, payment_id, expected: expected, authorization: authorization)
      sent = true
      create_refund(charge, amount)
    end
  rescue ::Stripe::AuthenticationError
    marker.release
    raise
  rescue *REJECTIONS => e
    marker.release
    raise unless sent

    Rails.logger.error("[Captain::Stripe] refund rejected for conversation #{@session.conversation.id}: #{e.class} #{e.code}")
    REJECTED
  rescue StandardError
    # After the request went out, a timeout or a server error leaves the result unknown, so the marker stays
    return REQUEST_PENDING if sent

    marker.release
    raise
  end

  def verify_refund!(limits, payment_id, expected:, authorization:)
    charge = @session.billing.owned_payment(payment_id)
    amount = Captain::Stripe::RefundRules.new(limits: limits, charge: charge, billing: @session.billing).check!
    if expected[:amount].present? && (amount != expected[:amount] || charge.currency.to_s.downcase != expected[:currency].to_s.downcase)
      raise AmountChanged, charge
    end

    authorization.recheck!(charge)
    Rails.logger.info("[Captain::Stripe] refund rules passed for #{charge.id} in conversation #{@session.conversation.id}, sending the refund")
    [charge, amount]
  end

  def create_refund(charge, amount)
    conversation = @session.conversation
    ::Stripe::Refund.create(
      { charge: charge.id, amount: amount, reason: 'requested_by_customer',
        metadata: { chatwoot_account_id: conversation.account_id, chatwoot_conversation_id: conversation.display_id } },
      @session.options.merge(idempotency_key: idempotency_key(charge))
    )
  end

  # The same conversation asking again for the same payment in the same state gets Stripe's first answer back
  def idempotency_key(charge)
    Digest::SHA256.hexdigest("chatwoot-captain-refund:#{@session.conversation.id}:#{charge.id}:#{charge.amount_refunded}")
  end

  # Two conversations of one customer could both pass the refund count before either refund exists in Stripe
  def with_customer_lock
    email = @session.verified_email.strip.downcase
    key = format(::Redis::RedisKeys::CAPTAIN_STRIPE_REFUND_LOCK, account_id: @session.conversation.account_id,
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

  def record_refund(marker, refund)
    amount = Captain::Stripe::Money.format(refund.amount, refund.currency)
    result = refund_result_message(refund, amount)
    finish_marker(marker, result)
    add_refund_note(refund, amount)
    result
  end

  def refund_result_message(refund, amount)
    case refund.status
    when 'succeeded'
      "Refunded #{amount} for payment #{refund.charge}. Stripe refund ID: #{refund.id}, status: succeeded. " \
      'The money usually reaches the customer in 5 to 10 business days.'
    when 'pending'
      "Refund of #{amount} for payment #{refund.charge} was submitted to Stripe and is currently pending " \
      "(Stripe refund ID: #{refund.id}, status: pending). Tell the customer the refund was submitted and is pending " \
      'processing; do not say it has already completed.'
    when 'requires_action'
      "Refund of #{amount} for payment #{refund.charge} requires customer action before Stripe can send the money " \
      "(Stripe refund ID: #{refund.id}, status: requires_action).#{next_action_details(refund)} Do not tell the " \
      'customer the money is on its way. Tell them Stripe needs additional details from them (check their email from ' \
      'Stripe) or offer to connect them with a support agent.'
    else
      "Stripe did not complete the refund of #{amount} for payment #{refund.charge} " \
      "(Stripe refund ID: #{refund.id}, status: #{refund.status}). Do not tell the customer it was refunded. " \
      'Offer to connect the customer with a support agent.'
    end
  end

  def next_action_details(refund)
    display_details = refund.try(:next_action)&.try(:display_details)
    email = display_details&.try(:email_sent)&.try(:email_sent_to)
    return " Stripe emailed instructions to #{email}." if email.present?

    ''
  end

  def finish_marker(marker, result)
    marker.finish(result)
  rescue StandardError => e
    Rails.logger.error("[Captain::Stripe] refund marker update failed for conversation #{@session.conversation.id}: #{e.class} - #{e.message}")
  end

  # Agents see the refund even when Captain's reply is discarded or an agent took the conversation.
  # Stripe already made the refund, so a failure here is logged and the caller still gets the result.
  def add_refund_note(refund, amount)
    conversation = @session.conversation
    note_key = refund.status == 'succeeded' ? 'captain.stripe.refund_note' : 'captain.stripe.refund_status_note'
    conversation.messages.create!(
      account: conversation.account, inbox: conversation.inbox, sender: @assistant, message_type: :outgoing, private: true,
      content: I18n.t(note_key, amount: amount, payment_id: refund.charge, refund_id: refund.id, status: refund.status)
    )
  rescue StandardError => e
    Rails.logger.error("[Captain::Stripe] refund note failed for conversation #{conversation.id}: #{e.class} - #{e.message}")
  end
end
