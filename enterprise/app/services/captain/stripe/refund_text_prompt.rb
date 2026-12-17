# The refund questions Captain asks on channels that cannot send a button tap back to the server: a numbered list of
# the payments that can be refunded, then one confirmation that restates the payment. Code writes both messages and
# verifies in Ruby that the customer's latest reply explicitly matches the confirmation word before refunding, while
# binding the confirmation to the exact refundable amount and currency shown to the customer.
class Captain::Stripe::RefundTextPrompt
  LIST = 'list'.freeze
  CONFIRM = 'text_confirm'.freeze
  NONE = :none
  NOT_CONFIRMED = :not_confirmed
  WAITING = :waiting
  AFFIRMATIVE_WORDS = ['yes', 'yes please', 'confirm'].freeze

  Confirmation = Struct.new(:payment_id, :amount, :currency)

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

  def confirm(charge, changed: false)
    refundable_amount = charge.amount - charge.amount_refunded
    currency = charge.currency.to_s.downcase
    amount_text = Captain::Stripe::Money.format(refundable_amount, currency)
    saved_label = read(list_key)&.dig('labels', charge.id)
    label = !changed && saved_label&.start_with?(amount_text) ? saved_label : Captain::Stripe::PaymentLabels.new(locale).for([charge]).first
    prompt_key = changed ? 'text_confirm_amount_changed' : 'text_confirm'
    message = post(CONFIRM, t(prompt_key, payment: label))
    save(confirmation_key, { payment_id: charge.id, amount: refundable_amount, currency: currency, message_id: message.id })
  end

  def pending_payment_id
    read(confirmation_key)&.fetch('payment_id')
  end

  # Returns a Confirmation when the customer explicitly affirmed the confirmation asked for this payment (and consumes
  # it when consume is true). Returns WAITING when the customer has not written since, NOT_CONFIRMED when the customer
  # replied without an explicit affirmative (canceling the confirmation), or nil when none was asked, it expired, or
  # Captain already replied to the customer's answer.
  def confirmation(payment_id, consume: true)
    stored, state = matching_confirmation(payment_id)
    return unless state

    later = @conversation.messages.where(Message.arel_table[:id].gt(state['message_id']))
    latest_incoming = later.incoming.reorder(id: :desc).first
    return WAITING unless latest_incoming
    return cancel_confirmation if later.outgoing.exists?(private: false)
    return nil unless consume

    consume_confirmation(stored, state, latest_incoming)
  end

  def cancel_confirmation
    ::Redis::Alfred.delete(confirmation_key)
    nil
  end

  private

  def matching_confirmation(payment_id)
    stored = ::Redis::Alfred.get(confirmation_key)
    state = JSON.parse(stored) if stored
    return [stored, state] if state && state['payment_id'] == payment_id

    [nil, nil]
  end

  def consume_confirmation(stored, state, latest_incoming)
    unless affirmative_reply?(latest_incoming.content)
      cancel_confirmation
      return NOT_CONFIRMED
    end

    return unless ::Redis::Alfred.delete_if_equals(confirmation_key, stored) == [1]

    Confirmation.new(state['payment_id'], state['amount'], state['currency'])
  end

  def affirmative_reply?(content)
    return false unless content.is_a?(String)

    normalized = content.strip.downcase.gsub(/[,!.?]+\z/, '').gsub(/[,\s]+/, ' ').strip
    allowed_confirm_words.include?(normalized)
  end

  def allowed_confirm_words
    localized = I18n.t('captain.stripe.refund_prompt.text_confirm_words', locale: locale, default: '')
                    .to_s.split(',').map { |word| word.strip.downcase }.reject(&:blank?)
    (AFFIRMATIVE_WORDS + localized).uniq
  end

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
