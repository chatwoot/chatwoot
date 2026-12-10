class Instagram::SendOnInstagramService < Instagram::BaseSendService
  private

  # Instagram comment conversations reply publicly via the Comments API,
  # while DMs continue through the parent (messaging) flow.
  def perform_reply
    return send_comment_reply if instagram_comment_conversation?

    super
  end

  def instagram_comment_conversation?
    message.conversation.additional_attributes['type'] == 'instagram_comment'
  end

  def send_comment_reply
    # The Comments API only accepts text. Fail explicitly instead of publishing the text
    # and silently dropping the attachments.
    return mark_comment_reply_unsupported if message.content.blank? || message.attachments.any?

    comment_id = reply_target_comment_id
    return mark_comment_reply_failed('Instagram comment reply target is invalid or missing.') if comment_id.blank?

    response = HTTParty.post(
      "#{channel.base_uri}/#{comment_id}/replies",
      query: { access_token: channel.access_token },
      body: { message: message.outgoing_content },
      timeout: 10
    )
    process_comment_response(response)
  rescue Timeout::Error, SocketError, SystemCallError, OpenSSL::SSL::SSLError => e
    Rails.logger.warn("Instagram comment reply transport error: #{e.class} : message ##{message.id}")
    mark_comment_reply_failed('Instagram comment reply could not be confirmed. Check Instagram before retrying.')
  end

  def mark_comment_reply_unsupported
    Messages::StatusUpdateService.new(
      message, 'failed', 'Instagram comment replies support text only; attachments are not supported.'
    ).perform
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
    target.content_attributes['type'] == 'instagram_comment' && target.source_id == comment_id &&
      target.content_attributes['instagram_comment_id'] == comment_id && target.content_attributes['instagram_media_id'].present? &&
      target.content_attributes['instagram_media_id'] == message.conversation.additional_attributes['instagram_media_id']
  end

  def mark_comment_reply_failed(error)
    Messages::StatusUpdateService.new(message, 'failed', error).perform
  end

  def process_comment_response(response)
    parsed = response.parsed_response
    return mark_comment_reply_failed('Instagram Comments API returned an invalid response.') if invalid_comment_response?(response, parsed)

    if response.success? && parsed['error'].blank?
      message.update!(source_id: parsed['id'])
    else
      error = external_error(parsed)
      Rails.logger.error("Instagram comment reply error: #{error} : message ##{message.id}")
      Messages::StatusUpdateService.new(message, 'failed', error).perform
    end
  rescue JSON::ParserError
    mark_comment_reply_failed('Instagram Comments API returned an invalid response.')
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
