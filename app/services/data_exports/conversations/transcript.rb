class DataExports::Conversations::Transcript
  DETAILS = {
    'input_select' => [{ items: [:title, :value] }, { submitted_values: [:title, :value] }],
    'input_email' => [:submitted_email],
    'input_text' => [{ submitted_values: [:name, :value] }],
    'input_textarea' => [{ submitted_values: [:name, :value] }],
    'form' => [{ items: [:type, :name, :label, :placeholder, { options: [:label, :value] }] }, { submitted_values: [:name, :title, :value] }],
    'cards' => [{ items: [:title, :description, { actions: [:type, :text] }] }],
    'article' => [{ items: [:title, :description] }],
    'input_csat' => [{ submitted_values: [:name, :value] }],
    'incoming_email' => [{ email: [:subject, { text_content: [:full, :reply] }] }]
  }.freeze

  def self.record(message, display_id)
    deleted = message.deleted == true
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
    fields = DETAILS[message.content_type]
    return {} unless fields

    ActionController::Parameters.new(message.content_attributes).permit(*fields).to_h
  end

  def self.attachments(message)
    message.attachments.map { |attachment| { name: attachment.file.blob&.filename&.to_s, type: attachment.file_type } }
  end
end
