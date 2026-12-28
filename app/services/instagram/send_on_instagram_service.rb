class Instagram::SendOnInstagramService < Instagram::BaseSendService
  BOT_SENDER_TYPES = %w[AgentBot Captain::Assistant].freeze

  private

  # Instagram comment conversations reply publicly via the Comments API,
  # while DMs continue through the parent (messaging) flow.
  def perform_reply
    return send_comment_reply if message.conversation.instagram_comment?

    super
  end

  def send_comment_reply
    # The Comments API only accepts text. Fail explicitly instead of publishing the text
    # and silently dropping the attachments.
    return mark_comment_reply_unsupported if message.content.blank? || message.attachments.any?
    return mark_comment_reply_failed(I18n.t('errors.instagram.comment_reply.sender_not_allowed')) unless public_reply_sender_allowed?

    comment_id = reply_target_comment_id
    return mark_comment_reply_failed(I18n.t('errors.instagram.comment_reply.invalid_target')) if comment_id.blank?

    process_comment_response(post_comment_reply(comment_id))
  rescue Timeout::Error, SocketError, SystemCallError, OpenSSL::SSL::SSLError, EOFError, Net::HTTPBadResponse => e
    Rails.logger.warn("Instagram comment reply transport error: #{e.class} : message ##{message.id}")
    mark_comment_reply_failed(I18n.t('errors.instagram.comment_reply.unconfirmed'))
  end

  def post_comment_reply(comment_id)
    HTTParty.post(
      "#{channel.base_uri}/#{comment_id}/replies",
      query: { access_token: channel.access_token },
      body: { message: message.outgoing_content },
      timeout: 10
    )
  end

  # Agents can always reply. Bots need ENABLE_INSTAGRAM_COMMENT_BOT_REPLIES. Messages without a
  # sender (templates, automation rules) are never published under a comment.
  def public_reply_sender_allowed?
    return true if message.sender.is_a?(User)

    BOT_SENDER_TYPES.include?(message.sender_type) && Channel::Instagram.comment_bot_replies_enabled?
  end

  def mark_comment_reply_unsupported
    Messages::StatusUpdateService.new(message, 'failed', I18n.t('errors.instagram.comment_reply.text_only')).perform
  end

  # Only use the destination persisted when the reply was created. Missing or
  # stale targets must not silently redirect a public reply to another comment.
  def reply_target_comment_id
    comment_id = message.content_attributes['instagram_comment_id']
    return unless comment_id.is_a?(String) && comment_id.present?

    target = message.conversation.messages.incoming.find_by(id: message.in_reply_to)
    return unless valid_comment_target?(target, comment_id)

    comment_id
  end

  def valid_comment_target?(target, comment_id)
    target && !target.private? && target.inbox_id == message.inbox_id && target.account_id == message.account_id &&
      comment_target_metadata_matches?(target, comment_id)
  end

  def comment_target_metadata_matches?(target, comment_id)
    target.content_attributes['type'] == 'instagram_comment' && target.instagram_comment_reply_destination == comment_id &&
      target.content_attributes['instagram_comment_id'] == target.source_id && target.content_attributes['instagram_media_id'].present? &&
      target.content_attributes['instagram_media_id'] == message.conversation.additional_attributes['instagram_media_id']
  end

  def mark_comment_reply_failed(error)
    Messages::StatusUpdateService.new(message, 'failed', error).perform
  end

  def process_comment_response(response)
    parsed = response.parsed_response
    return mark_comment_reply_failed(I18n.t('errors.instagram.comment_reply.invalid_response')) if invalid_comment_response?(response, parsed)

    if response.success? && parsed['error'].blank?
      message.update!(source_id: parsed['id'])
    else
      error = external_error(parsed)
      Rails.logger.error("Instagram comment reply error: #{error} : message ##{message.id}")
      Messages::StatusUpdateService.new(message, 'failed', error).perform
    end
  rescue JSON::ParserError
    mark_comment_reply_failed(I18n.t('errors.instagram.comment_reply.invalid_response'))
  end

  def invalid_comment_response?(response, parsed)
    return true unless parsed.is_a?(Hash)
    return true unless parsed['error'].nil? || parsed['error'].is_a?(Hash)
    return false unless response.success? && parsed['error'].blank?

    !parsed['id'].is_a?(String) || parsed['id'].blank?
  end

  def channel_class
    Channel::Instagram
  end

  # Deliver a message with the given payload.
  # https://developers.facebook.com/docs/instagram-platform/instagram-api-with-instagram-login/messaging-api
  def send_message(message_content)
    access_token = channel.access_token
    query = { access_token: access_token }
    instagram_id = channel.instagram_id.presence || 'me'

    response = HTTParty.post(
      "#{channel.base_uri}/#{instagram_id}/messages",
      body: message_content,
      query: query
    )

    process_response(response, message_content)
  end

  def merge_human_agent_tag(params)
    global_config = GlobalConfig.get('ENABLE_INSTAGRAM_CHANNEL_HUMAN_AGENT')

    return params unless global_config['ENABLE_INSTAGRAM_CHANNEL_HUMAN_AGENT'] && human_agent_tag_applicable?

    params[:messaging_type] = 'MESSAGE_TAG'
    params[:tag] = 'HUMAN_AGENT'
    params
  end
end
