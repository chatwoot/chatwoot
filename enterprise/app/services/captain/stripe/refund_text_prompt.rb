# The refund questions Captain asks on channels that cannot send a button tap back to the server: a numbered list of
# the payments that can be refunded, then one confirmation that restates the payment. Code writes both messages. The
# model reads the customer's answer, because the words of a yes differ by language, and code checks the two facts it
# can check: a confirmation was asked for this payment, and the customer sent a message after it.
class Captain::Stripe::RefundTextPrompt
  LIST = 'list'.freeze
  CONFIRM = 'text_confirm'.freeze
  NONE = :none
  CONFIRMED = :confirmed
  WAITING = :waiting

  def initialize(conversation:, assistant:)
    @conversation = conversation
    @assistant = assistant
  end

  # A new list ends the earlier confirmation, so a yes to the list cannot count as a yes to a payment asked before it
  def list(charges)
    cancel_confirmation
    labels = Captain::Stripe::PaymentLabels.new(locale).for(charges)
    post(LIST, list_text(labels))
    payment_ids = charges.map(&:id)
    numbers = payment_ids.each_with_index.to_h { |payment_id, index| [(index + 1).to_s, payment_id] }
    save(list_key, { choices: numbers.merge((charges.size + 1).to_s => nil), labels: payment_ids.zip(labels).to_h })
  end

  # The payment behind a number of the last list, NONE for its last line, or nil when there is no such line
  def chosen(number)
    choices = read(list_key)&.fetch('choices')
    key = number.to_s if number.is_a?(Integer) || number.is_a?(String)
    return unless choices&.key?(key)

    choices[key] || NONE
  end

  def confirm(charge)
    label = read(list_key)&.dig('labels', charge.id) || Captain::Stripe::PaymentLabels.new(locale).for([charge]).first
    message = post(CONFIRM, t('text_confirm', payment: label))
    save(confirmation_key, { payment_id: charge.id, message_id: message.id })
  end

  def pending_payment_id
    read(confirmation_key)&.fetch('payment_id')
  end

  # CONFIRMED when the customer answered the confirmation asked for this payment, which also uses the confirmation
  # up. WAITING when it was asked and the customer has not written since. Nil when none was asked, it expired, or
  # Captain already replied to the customer's answer, so a later yes to something else cannot count as this yes.
  def confirmation(payment_id)
    stored = ::Redis::Alfred.get(confirmation_key)
    state = JSON.parse(stored) if stored
    return unless state && state['payment_id'] == payment_id

    later = @conversation.messages.where(Message.arel_table[:id].gt(state['message_id']))
    return WAITING unless later.incoming.exists?
    return cancel_confirmation if later.outgoing.exists?(private: false)

    CONFIRMED if ::Redis::Alfred.delete_if_equals(confirmation_key, stored) == [1]
  end

  def cancel_confirmation
    ::Redis::Alfred.delete(confirmation_key)
    nil
  end

  private

  def list_text(labels)
    lines = (labels + [t('text_none')]).each_with_index.map { |label, index| t('text_line', number: index + 1, payment: label) }
    [t('text_list', count: labels.size), *lines].join("\n")
  end

  def post(kind, content)
    @conversation.messages.create!(account: @conversation.account, inbox: @conversation.inbox, sender: @assistant,
                                   message_type: :outgoing, content: content,
                                   additional_attributes: { Captain::Stripe::RefundPrompt::MARKER => kind })
  end

  def save(key, state)
    ::Redis::Alfred.set(key, state.to_json, ex: Captain::Stripe::RefundPrompt::TTL.to_i)
  end

  def read(key)
    stored = ::Redis::Alfred.get(key)
    JSON.parse(stored) if stored
  end

  def list_key
    format(::Redis::RedisKeys::CAPTAIN_STRIPE_REFUND_LIST, conversation_id: @conversation.id)
  end

  def confirmation_key
    format(::Redis::RedisKeys::CAPTAIN_STRIPE_REFUND_CONFIRMATION, conversation_id: @conversation.id)
  end

  def locale
    @conversation.account.locale
  end

  def t(key, **)
    I18n.t("captain.stripe.refund_prompt.#{key}", locale: locale, **)
  end
end
