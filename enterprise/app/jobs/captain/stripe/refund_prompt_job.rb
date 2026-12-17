# Runs when a visitor taps a button of a refund prompt in the widget. The tap of the confirm button is the only thing
# that sends a refund from the widget. A choice the code cannot act on gives the turn back to Captain, which reads the
# customer's choice from the conversation and replies.
class Captain::Stripe::RefundPromptJob < ApplicationJob
  queue_as :default

  def perform(message)
    @message = message
    @conversation = message.conversation
    @assistant = @conversation.inbox.captain_assistant
    return unless @assistant && claim_answer

    @prompt = Captain::Stripe::RefundPrompt.new(conversation: @conversation, assistant: @assistant)
    choice = @prompt.take_choice(message)
    return unless captain_handling?
    return @prompt.say('expired') unless choice

    act_on(choice)
  end

  private

  # A prompt is answered once. Later taps, and updates replayed by the visitor, stop here.
  def claim_answer
    @message.with_lock do
      attributes = @message.additional_attributes.to_h
      next false if attributes[Captain::Stripe::RefundPrompt::ANSWERED]

      @message.update!(additional_attributes: attributes.merge(Captain::Stripe::RefundPrompt::ANSWERED => true))
    end
  end

  def captain_handling?
    @conversation.reload.pending? &&
      @conversation.account.feature_enabled?('captain_integration') &&
      @conversation.inbox.captain_assistant.present?
  end

  def act_on(choice)
    session = Captain::Stripe::Session.new(account: @conversation.account, conversation: @conversation)
    return decline(session, choice) if choice.payment_id.nil?

    choice.kind == Captain::Stripe::RefundPrompt::CONFIRM ? refund(session, choice) : confirm(session, choice)
  rescue Captain::ParamSources::Unavailable
    Rails.logger.info("[Captain::Stripe] email verification expired before refund prompt tap for conversation #{@conversation.id}")
    choice.payment_id ? @prompt.say('verification_expired') : reply_with_captain
  rescue Captain::Stripe::Refused => e
    refuse(choice, e)
  rescue Integrations::Stripe::Connection::ReauthorizationRequired, ::Stripe::StripeError, OAuth2::Error, Faraday::Error => e
    # A connection Stripe no longer accepts is marked, so the admin is asked to connect again, as the tools do
    session.connection.prompt_reauthorization_if_needed(e)
    refuse(choice, e)
  end

  # The refusal comes from code and names no payment, so the customer is never told about a payment they did not tap
  def refuse(choice, error)
    Rails.logger.error("[Captain::Stripe] refund prompt failed for conversation #{@conversation.id}: #{error.class} - #{error.message.truncate(120)}")
    choice.payment_id ? @prompt.say('refused') : reply_with_captain
  end

  # After "no" on a confirmation the customer picks again from the payments the rules allow. With nothing to pick
  # from, or after "none of these" on the list, Captain replies.
  def decline(session, choice)
    limits = session.settings.refund_limits
    charges = limits && choice.kind == Captain::Stripe::RefundPrompt::CONFIRM ? session.billing.refundable_payments(limits) : []
    return reply_with_captain unless charges.many?

    @prompt.ask(charges)
  end

  def confirm(session, choice)
    limits = session.settings.refund_limits
    raise Captain::Stripe::Refused, Captain::Stripe::Refund::REFUNDS_OFF unless limits

    charge = session.billing.owned_payment(choice.payment_id)
    Captain::Stripe::RefundRules.new(limits: limits, charge: charge, billing: session.billing).check!
    @prompt.confirm(charge, label: Captain::Stripe::RefundPrompt.answer(@message))
  end

  def refund(session, choice)
    result = Captain::Stripe::Refund.new(session: session, assistant: @assistant).perform(
      choice.payment_id, expected_amount: choice.amount, expected_currency: choice.currency
    )
    return @prompt.say('refused') if result.message == Captain::Stripe::Refund::REJECTED
    return say_refund_outcome(result.refund) if result.refund

    # No refund from this tap: the result of the request is unknown, or an earlier request already refunded this payment
    @prompt.say(result.message == Captain::Stripe::Refund::REQUEST_PENDING ? 'pending' : 'already_refunded')
  rescue Captain::Stripe::Refund::AmountChanged => e
    @prompt.confirm(e.charge, changed: true)
  end

  def say_refund_outcome(refund)
    amount = Captain::Stripe::Money.format(refund.amount, refund.currency)
    case refund.status
    when 'succeeded' then @prompt.say('done', amount: amount)
    when 'pending' then @prompt.say('refund_pending', amount: amount)
    when 'requires_action' then @prompt.say('requires_action', amount: amount)
    else @prompt.say('failed', amount: amount)
    end
  end

  # The customer's choice is part of the message history, so Captain answers it like a typed message
  def reply_with_captain
    return handoff_for_usage_limit unless @conversation.inbox.captain_active?

    Captain::Conversation::ResponseBuilderJob.perform_later(@conversation, @assistant)
  end

  def handoff_for_usage_limit
    Rails.logger.info("Captain limit exceeded, performing handoff on refund prompt tap for conversation: #{@conversation.id}")
    @conversation.messages.create!(
      message_type: :outgoing,
      account_id: @conversation.account.id,
      inbox_id: @conversation.inbox.id,
      content: 'Transferring to another agent for further assistance.'
    )
    @conversation.bot_handoff!
    Captain::ConversationEvents.handed_off(
      conversation: @conversation,
      assistant: @assistant,
      source: Captain::ConversationEvents::Sources::USAGE_LIMIT,
      reason_category: :usage_limit,
      at: Time.current
    )
  end
end
