class Email::SendOnEmailService < Base::SendOnChannelService
  private

  def channel_class
    Channel::Email
  end

  def perform_reply
    return unless message.email_notifiable_message?
    return mark_failed(I18n.t('errors.account.suspended')) unless message.account.active?
    return mark_failed(I18n.t('errors.account.email_limit_exceeded')) unless channel_email_capacity_reserved?

    deliver_reply
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: message.account).capture_exception
    Messages::StatusUpdateService.new(message, 'failed', e.message).perform
  end

  def deliver_reply
    reply_mail = ConversationReplyMailer.with(account: message.account).email_reply(message).deliver_now
    Rails.logger.info("Email message #{message.id} sent with source_id: #{reply_mail.message_id}")
    message.update(source_id: reply_mail.message_id)
  end

  def channel_email_capacity_reserved?
    return true unless channel.sends_via_installation_mailer? && message.account.channel_email_limit_enforced?

    recipient_count = message.email_recipients.size
    recipient_count <= Account::MAX_CHANNEL_EMAIL_RECIPIENTS && message.account.reserve_channel_email_send_capacity(recipient_count)
  end

  def mark_failed(error)
    Messages::StatusUpdateService.new(message, 'failed', error).perform
  end
end
