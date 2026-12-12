# The buttons Captain shows in the website widget before a refund: which payment, then a confirmation. Each button
# value is a random token. The payment a token stands for is kept on the server, so a visitor can only choose among
# the payments this prompt offered, and a refund is sent only for the token of the confirm button. Everything in
# submitted_values comes from the visitor, so only a plain string value is read from it.
class Captain::Stripe::RefundPrompt
  MARKER = 'captain_stripe_refund_prompt'.freeze
  ANSWERED = 'captain_stripe_refund_prompt_answered'.freeze
  PICK = 'pick'.freeze
  CONFIRM = 'confirm'.freeze
  TTL = 15.minutes
  MAX_DESCRIPTION_LENGTH = 80

  Choice = Struct.new(:kind, :payment_id)

  def self.supported?(conversation)
    conversation.inbox.channel_type == 'Channel::WebWidget'
  end

  def self.prompt?(message)
    message.input_select? && message.additional_attributes.to_h.key?(MARKER)
  end

  def self.open?(message)
    prompt?(message) && message.submitted_values.blank? && !message.additional_attributes[ANSWERED]
  end

  def initialize(conversation:, assistant:)
    @conversation = conversation
    @assistant = assistant
  end

  # Asks which payment when there is more than one, and goes straight to the confirmation for one
  def ask(charges)
    return confirm(charges.first) if charges.one?

    choices = charges.to_h { |charge| [SecureRandom.hex(16), charge.id] }
    items = charges.zip(choices.keys).map { |charge, token| { title: payment_title(charge), value: token } }
    none = SecureRandom.hex(16)
    post(PICK, t('pick', count: charges.size), items + [{ title: t('none'), value: none }], choices.merge(none => nil))
  end

  def confirm(charge)
    amount = Captain::Stripe::Money.format(charge.amount - charge.amount_refunded, charge.currency)
    accept = SecureRandom.hex(16)
    decline = SecureRandom.hex(16)
    items = [{ title: t('accept', amount: amount), value: accept }, { title: t('decline'), value: decline }]
    post(CONFIRM, t('confirm', payment: payment_title(charge)), items, { accept => charge.id, decline => nil })
  end

  # The choice behind the button the visitor tapped, or nil when the prompt expired or the value is not one of its
  # buttons. Reading it removes it, so one prompt is answered once.
  def take_choice(message)
    key = self.class.key(message)
    stored = ::Redis::Alfred.get(key)
    return unless stored && ::Redis::Alfred.delete_if_equals(key, stored)

    state = JSON.parse(stored)
    value = message.submitted_values.first['value'] if self.class.answer(message)
    return unless value && state['choices'].key?(value)

    Choice.new(state['kind'], state['choices'][value])
  end

  def say(key, **)
    create_message(content: t(key, **))
  end

  # The title of the button the visitor tapped, taken from the prompt's own buttons and never from what was submitted
  def self.answer(message)
    submitted = message.submitted_values
    value = submitted.first['value'] if submitted.is_a?(Array) && submitted.first.is_a?(Hash)
    return unless value.is_a?(String)

    message.items.find { |item| item['value'] == value }&.dig('title')
  end

  def self.key(message)
    format(::Redis::RedisKeys::CAPTAIN_STRIPE_REFUND_PROMPT, message_id: message.id)
  end

  private

  def post(kind, content, items, choices)
    message = create_message(content: content, content_type: :input_select, content_attributes: { items: items },
                             additional_attributes: { MARKER => kind })
    ::Redis::Alfred.set(self.class.key(message), { kind: kind, choices: choices }.to_json, ex: TTL.to_i)
    message
  end

  def create_message(**attributes)
    @conversation.messages.create!(account: @conversation.account, inbox: @conversation.inbox, sender: @assistant,
                                   message_type: :outgoing, **attributes)
  end

  def payment_title(charge)
    amount = Captain::Stripe::Money.format(charge.amount - charge.amount_refunded, charge.currency)
    date = I18n.l(Time.zone.at(charge.created).to_date, format: :long)
    description = charge.description.to_s.squish.truncate(MAX_DESCRIPTION_LENGTH)
    return t('payment', amount: amount, date: date) if description.blank?

    t('payment_with_description', amount: amount, date: date, description: description)
  end

  def t(key, **)
    I18n.with_locale(@conversation.account.locale) { I18n.t("captain.stripe.refund_prompt.#{key}", **) }
  end
end
