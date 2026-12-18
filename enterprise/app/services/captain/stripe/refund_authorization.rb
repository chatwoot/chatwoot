class Captain::Stripe::RefundAuthorization
  def initialize(session:, authorizing_message_id:)
    @session = session
    @authorizing_message_id = authorizing_message_id
    @snapshot = build_snapshot
  end

  def recheck!(charge)
    conversation = @session.conversation.reload
    raise Captain::Stripe::Refused, Captain::Stripe::Refund::STALE_AUTHORIZATION if superseded?(conversation)

    fresh_settings = Captain::Stripe::Settings.for(conversation.account)
    raise Captain::Stripe::Refused, Captain::Stripe::Refund::STALE_AUTHORIZATION unless matching_policy?(fresh_settings)

    Captain::Stripe::RefundRules.new(limits: fresh_settings.refund_limits, charge: charge, billing: @session.billing).check_payment!
  end

  private

  def build_snapshot
    conversation = @session.conversation
    hook = @session.hook
    {
      pending: conversation.pending?,
      assignee_id: conversation.assignee_id,
      assistant_id: conversation.inbox.captain_assistant&.id,
      hook_id: hook.id,
      reference_id: hook.reference_id,
      livemode: hook.settings['livemode']
    }
  end

  def superseded?(conversation)
    ownership_changed?(conversation) || newer_customer_message?(conversation)
  end

  def ownership_changed?(conversation)
    return true if @snapshot[:pending] && !conversation.pending?
    return true if conversation.assignee_id.present? && conversation.assignee_id != @snapshot[:assignee_id]

    @snapshot[:assistant_id].present? && conversation.inbox.reload.captain_assistant&.id != @snapshot[:assistant_id]
  end

  def newer_customer_message?(conversation)
    return false if @authorizing_message_id.blank?

    conversation.messages.incoming.where(Message.arel_table[:id].gt(@authorizing_message_id)).exists?
  end

  def matching_policy?(fresh_settings)
    return false unless fresh_settings&.enabled? && fresh_settings.refund_limits.present?

    fresh_hook = fresh_settings.hook
    fresh_hook.id == @snapshot[:hook_id] &&
      fresh_hook.reference_id == @snapshot[:reference_id] &&
      fresh_hook.settings['livemode'] == @snapshot[:livemode]
  end
end
