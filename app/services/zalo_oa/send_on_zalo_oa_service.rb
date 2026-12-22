class ZaloOa::SendOnZaloOaService < Base::SendOnChannelService
  private

  def channel_class
    Channel::ZaloOa
  end

  def perform_reply
    return send_zbs_template if zbs_payload.present?

    message.attachments.present? ? send_attachments : send_text
  rescue ZaloOa::MessageSender::WindowError, ZaloOa::MessageSender::PermanentError => e
    message.update!(status: :failed, external_error: e.message)
  end

  # ZBS template messages are billed by Zalo and sit outside the consultation window, so they
  # neither need nor update it.
  def send_zbs_template
    msg_id = ZaloOa::Client.send_zbs_template(
      channel.valid_access_token,
      **zbs_payload.slice('phone', 'template_id', 'template_data', 'tracking_id').symbolize_keys
    )
    message.update!(source_id: msg_id)
  rescue ZaloOa::Client::Error => e
    message.update!(status: :failed, external_error: I18n.with_locale(message.account.locale) { e.zbs_description })
  end

  def zbs_payload
    message.content_attributes['zbs']
  end

  def send_text
    return if message.outgoing_content.blank?

    record_external_id(sender.send_text(user_id, message.outgoing_content, quoted_message_id))
    record_outbound
  end

  # Zalo has no multi-attachment send, so each attachment becomes its own Zalo message. Ids are
  # recorded as each send succeeds, so a partial failure keeps what was delivered, a retry resumes
  # instead of re-sending, and ZaloOa::IncomingMessageService can match every echo.
  def send_attachments
    caption = external_message_ids.empty? ? message.outgoing_content : nil
    message.attachments.drop(external_message_ids.size).each do |attachment|
      begin
        record_external_id(sender.send_attachment(user_id, attachment, caption))
      rescue ZaloOa::MessageSender::FileRejectedError => e
        record_external_id(sender.send_text(user_id, attachment_fallback_text(attachment, e), nil))
      end
      record_outbound
      caption = nil # only the first attachment carries the caption
    end
  end

  def attachment_fallback_text(attachment, error)
    filename = attachment.file.filename.to_s.presence || 'file'
    url = attachment.file_url
    Rails.logger.warn("Zalo OA attachment rejected for #{message.id}: #{error.message}; sent a download link")
    "📎 Tệp «#{filename}» không thể gửi trực tiếp qua Zalo. Bạn có thể tải tại đây:\n#{url}"
  end

  # Each attachment is its own Zalo message, and record_external_id writes source_id after the
  # first one succeeds. A partially-sent message therefore legitimately carries a source_id while
  # still having attachments to deliver, so the base class would otherwise skip the retry.
  # external_message_ids is only ever populated by our own sends, so an inbound oa_send_* echo
  # (source_id set, no recorded ids) still short-circuits correctly and cannot loop.
  def outgoing_message_originated_from_channel?
    return false if partially_sent?

    super
  end

  def partially_sent?
    external_message_ids.present? && external_message_ids.size < message.attachments.size
  end

  def external_message_ids
    message.content_attributes['external_message_ids'] || []
  end

  def record_external_id(zalo_message_id)
    return if zalo_message_id.blank?

    ids = external_message_ids + [zalo_message_id]
    message.update!(
      source_id: ids.first,
      content_attributes: message.content_attributes.merge('external_message_ids' => ids)
    )
    # Zalo echoes our own sends back as oa_send_* events within seconds; this lets
    # ZaloOa::IncomingMessageService recognise them without scanning the messages table.
    ::Redis::Alfred.setex(format(::Redis::Alfred::ZALO_OA_SENT_MESSAGE, inbox_id: inbox.id, zalo_message_id: zalo_message_id), true)
  end

  def sender
    @sender ||= ZaloOa::MessageSender.new(channel: channel, group: group?)
  end

  # A GMF group chat's contact inbox is keyed `group:<group_id>`; replies then go to the group.
  def group?
    contact_inbox.source_id.start_with?(Conversation::GROUP_THREAD_SOURCE_PREFIX)
  end

  def user_id
    contact_inbox.source_id.delete_prefix(Conversation::GROUP_THREAD_SOURCE_PREFIX)
  end

  # Group messages are free at any hour, so only one-to-one replies use up the consultation window.
  def record_outbound
    ZaloOa::ConsultationWindow.record_outbound(message.conversation) unless group?
  end

  def quoted_message_id
    message.content_attributes['in_reply_to_external_id'] unless group?
  end
end
