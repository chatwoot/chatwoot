# The buttons Captain shows in the website widget before a refund: which payment, then a confirmation. Each button
# value is a random token. The payment a token stands for is kept on the server, so a visitor can only choose among
# the payments this prompt offered, and a refund is sent only for the token of the confirm button. Everything in
# submitted_values comes from the visitor, so only a plain string value is read from it.
class Captain::Stripe::RefundPrompt
  MARKER = 'captain_stripe_refund_prompt'.freeze
  ANSWERED = 'captain_stripe_refund_prompt_answered'.freeze
  PICK = 'pick'.freeze
  CONFIRM = 'confirm'.freeze
  DISPLAY_TYPES = { PICK => 'payment_list', CONFIRM => 'confirmation' }.freeze
  REFUNDED = 'done'.freeze
  TTL = 15.minutes

  Choice = Struct.new(:kind, :payment_id, :amount, :currency)

  def self.supported?(conversation)
    conversation.inbox.channel_type == 'Channel::WebWidget'
  end

  def self.prompt?(message)
    message.input_select? && message.additional_attributes.to_h.key?(MARKER)
  end

  # The last refund question, with buttons or in text, posted after the given message. A tap on it or a later
  # activity message does not change the answer, so a turn can tell that it asked one.
  def self.shown_after(conversation, message_id)
    later = conversation.messages.outgoing.where(Message.arel_table[:id].gt(message_id.to_i)).reorder(id: :desc)
    later.find { |message| message.additional_attributes.to_h.key?(MARKER) }
  end

  def initialize(conversation:, assistant:)
    @conversation = conversation
    @assistant = assistant
  end

  # Asks which payment, also when only one can be refunded: the customer may mean a payment the rules left out
  def ask(charges)
    choices = charges.to_h { |charge| [SecureRandom.hex(16), charge.id] }
    payments = labels.details(charges).zip(choices.keys).map { |detail, token| detail.merge(value: token) }
    items = payments.map { |payment| payment.slice(:title, :value) }
    none = SecureRandom.hex(16)
    post(PICK, t('pick', count: charges.size), items + [{ title: t('none'), value: none }], choices.merge(none => nil), payments: payments)
  end

  # The label is the one the customer tapped, so a payment that got a time of day on the list keeps it here
  def confirm(charge, label: nil, changed: false)
    refundable_amount = Captain::Stripe::RefundRules.refundable_amount(charge)
    currency = charge.currency.to_s.downcase
    amount = Captain::Stripe::Money.format(refundable_amount, currency)
    accept = SecureRandom.hex(16)
    decline = SecureRandom.hex(16)
    items = [{ title: t('accept', amount: amount), value: accept }, { title: t('decline'), value: decline }]
    prompt_key = changed ? 'confirm_amount_changed' : 'confirm'
    prompt_label = !changed && label&.start_with?(amount) ? label : labels.for([charge]).first
    selection = { 'payment_id' => charge.id, 'amount' => refundable_amount, 'currency' => currency }
    post(CONFIRM, t(prompt_key, payment: prompt_label), items, { accept => selection, decline => nil })
  end

  # The choice behind the button the visitor tapped, or nil when the prompt expired or the value is not one of its
  # buttons. Reading it removes it, so one prompt is answered once.
  def take_choice(message)
    key = self.class.key(message)
    stored = ::Redis::Alfred.get(key)
    return unless stored && ::Redis::Alfred.delete_if_equals(key, stored) == [1]

    state = JSON.parse(stored)
    value = message.submitted_values.first['value'] if self.class.answer(message)
    return unless value && state['choices'].key?(value)

    build_choice(state['kind'], state['choices'][value])
  end

  def say(key, **)
    create_message(content: t(key, **), content_attributes: key == REFUNDED ? { display_type: 'success' } : {})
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

  def build_choice(kind, selected)
    return Choice.new(kind, selected['payment_id'], selected['amount'], selected['currency']) if selected.is_a?(Hash)

    Choice.new(kind, selected, nil, nil)
  end

  def post(kind, content, items, choices, **details)
    message = create_message(content: content, content_type: :input_select, additional_attributes: { MARKER => kind },
                             content_attributes: { items: items, display_type: DISPLAY_TYPES[kind], **details })
    ::Redis::Alfred.set(self.class.key(message), { kind: kind, choices: choices }.to_json, ex: TTL.to_i)
    message
  end

  def create_message(**attributes)
    @conversation.messages.create!(account: @conversation.account, inbox: @conversation.inbox, sender: @assistant,
                                   message_type: :outgoing, **attributes)
  end

  def labels
    Captain::Stripe::PaymentLabels.new(@conversation.account.locale)
  end

  def t(key, **)
    I18n.with_locale(@conversation.account.locale) { I18n.t("captain.stripe.refund_prompt.#{key}", **) }
  end
end
