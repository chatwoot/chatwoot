class DataExports::Conversations::Transcript
  EMAIL = [{ email: [:subject, { text_content: [:full, :reply, :quoted], html_content: [:reply, :quoted] }] }].freeze
  DETAILS = {
    'input_select' => [{ items: [:title, :value, :description] }, { submitted_values: [:name, :title, :value] }],
    'input_email' => [:submitted_email],
    'input_text' => [{ submitted_values: [:name, :value] }],
    'input_textarea' => [{ submitted_values: [:name, :value] }],
    'form' => [{ items: [:type, :name, :label, :title, :placeholder, :default, :required, { options: [:label, :value] }] },
               { submitted_values: [:name, :title, :value] }],
    'cards' => [{ items: [:title, :description, { actions: [:type, :text] }] }],
    'article' => [{ items: [:title, :description] }],
    'input_csat' => [:display_type, { submitted_values: [{ csat_survey_response: [:rating, :feedback_message] }] }],
    'voice_call' => [{ data: [:call_source, :call_direction, :status, :duration_seconds, { accepted_by: [:id, :name] }] }],
    'integrations' => [:type],
    'text' => EMAIL,
    'incoming_email' => EMAIL
  }.freeze

  def self.record(message, display_id)
    deleted = [true, 'true'].include?(message.deleted)
    sender = message.sender
    {
      conversation_display_id: display_id, message_id: message.id, created_at: message.created_at.utc.iso8601(6),
      message_type: message.message_type, private: message.private?,
      sender: sender && { type: message.sender_type, id: sender.id, name: sender.name },
      content_type: message.content_type, content: deleted ? nil : message.content, deleted: deleted,
      details: deleted ? {} : details(message), attachments: deleted ? [] : attachments(message)
    }
  end

  def self.details(message)
    return {} if message.text? && !message.content_attributes.key?('email')

    fields = DETAILS[message.content_type]
    return {} unless fields

    attributes = ActionController::Parameters.new(message.content_attributes).permit(*fields).to_h
    restore_inline_email_text(attributes) if message.incoming_email?
    attributes
  end

  # Inbound mail replaces plain-text image placeholders with signed blob URLs in the rendered full body.
  # The original body is still available in reply, before MailboxHelper embedded the inline images.
  def self.restore_inline_email_text(attributes)
    text = attributes.dig('email', 'text_content')
    return unless text && text['full'].is_a?(String) && text['reply'].is_a?(String)
    return unless text['full'].include?('<img src=') && text['full'].include?("#{ActiveStorage.routes_prefix}/blobs/")

    text['full'] = text.fetch('reply')
  end

  def self.attachments(message)
    message.attachments.map { |attachment| { name: attachment.file.blob&.filename&.to_s, type: attachment.file_type } }
  end
end
