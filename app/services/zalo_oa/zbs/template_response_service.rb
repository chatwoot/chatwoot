# Brings a customer's answer to a ZBS template back into the conversation the template was sent in:
# a quick-response button they tapped, or a service rating they submitted. Both events carry the
# Zalo msg_id of the template message, which miConnect stored as its source_id when sending.
class ZaloOa::Zbs::TemplateResponseService
  pattr_initialize [:inbox!, :params!]

  def perform
    template_message = inbox.messages.outgoing.find_by(source_id: msg_id) if msg_id.present?
    return if template_message.nil? || inbox.messages.exists?(source_id: source_id)

    template_message.conversation.messages.create!(message_attributes(template_message))
  end

  private

  def message_attributes(template_message)
    {
      account_id: inbox.account_id,
      inbox_id: inbox.id,
      message_type: :incoming,
      sender: template_message.conversation.contact,
      source_id: source_id,
      content: I18n.with_locale(inbox.account.locale) { content },
      content_attributes: { 'zbs_response' => response.slice(:rate, :option, :note, :feedbacks, :data).compact, 'in_reply_to' => template_message.id }
    }
  end

  def feedback?
    params[:event_name] == 'user_feedback'
  end

  def response
    @response ||= params[:message] || {}
  end

  def msg_id
    (feedback? ? response[:msg_id] : params[:msg_id]).to_s
  end

  # Zalo retries a webhook it did not get a 200 for, so the answer is recorded once.
  def source_id
    "zbs-response-#{msg_id}-#{response[:submit_time]}"
  end

  def content
    return I18n.t('conversations.messages.zbs_response.button', data: response[:data]) unless feedback?

    scale = response[:option] == 'three_emotions' ? 3 : 5
    lines = [I18n.t('conversations.messages.zbs_response.rating', rate: response[:rate], scale: scale)]
    lines << response[:note] if response[:note].present?
    lines << I18n.t('conversations.messages.zbs_response.feedbacks', feedbacks: response[:feedbacks].join(', ')) if response[:feedbacks].present?
    lines.join("\n")
  end
end
