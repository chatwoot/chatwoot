# The box the website widget shows for the one-time code. It is a form message, so other clients still show a field.
class Captain::EmailVerification::Prompt
  DISPLAY_TYPE = 'verification_code'.freeze

  pattr_initialize :message

  def self.prompt?(message)
    message.form? && message.content_attributes[:display_type] == DISPLAY_TYPE
  end

  def self.show(conversation:, assistant:, email:)
    locale = conversation.account.locale
    minutes = Captain::EmailVerification::Code::TTL.in_minutes.to_i
    conversation.messages.create!(
      account: conversation.account, inbox: conversation.inbox, sender: assistant, message_type: :outgoing, content_type: :form,
      content: I18n.t('captain.email_verification.prompt.note', locale: locale, email: email, minutes: minutes),
      content_attributes: {
        display_type: DISPLAY_TYPE,
        items: [{ name: 'code', type: 'text', label: I18n.t('captain.email_verification.prompt.title', locale: locale) }]
      }
    )
  end

  def self.shown_after(conversation, message_id)
    later = conversation.messages.outgoing.where(content_type: :form).where(Message.arel_table[:id].gt(message_id.to_i))
    later.reorder(id: :desc).find { |message| prompt?(message) }
  end

  # submitted_values comes from the visitor, so only a plain value is read from it
  def code
    submitted = message.submitted_values
    submitted.first['value'] if submitted.is_a?(Array) && submitted.first.is_a?(Hash)
  end

  # awaiting_reply keeps the widget's typing dots on until Captain answers
  def verified(email, awaiting_reply: false)
    attributes = { display_type: 'success' }
    attributes[:awaiting_reply] = true if awaiting_reply
    message.update!(content_type: :text, content: t('verified', email: email), content_attributes: attributes)
  end

  def wrong_code(attempts_left)
    message.update!(content_attributes: message.content_attributes.except('submitted_values').merge(error: t('wrong_code', count: attempts_left)))
  end

  def expired
    message.update!(content_type: :text, content: t('expired'), content_attributes: {})
  end

  private

  def t(key, **)
    I18n.t("captain.email_verification.prompt.#{key}", locale: message.account.locale, **)
  end
end
