class Messages::InReplyToMessageBuilder
  pattr_initialize [:message!, :in_reply_to!, :in_reply_to_external_id!]

  delegate :conversation, to: :message

  def perform
    return set_instagram_comment_target if instagram_comment_reply?

    set_in_reply_to_attribute if @in_reply_to.present? || @in_reply_to_external_id.present?
  end

  private

  def instagram_comment_reply?
    message.new_record? && !message.private? && message.source_id.blank? &&
      (message.outgoing? || message.template?) && conversation.inbox.channel_type == 'Channel::Instagram' &&
      conversation.additional_attributes['type'] == 'instagram_comment'
  end

  # Bind the destination before after_create_commit enqueues SendReplyJob. An
  # explicit selection must never fall back to another public comment.
  def set_instagram_comment_target
    target = selected_instagram_comment
    target = nil unless valid_instagram_comment?(target)
    message.content_attributes[:in_reply_to] = target&.id
    message.content_attributes[:in_reply_to_external_id] = target&.source_id
    message.content_attributes[:instagram_comment_id] = target&.content_attributes&.dig('instagram_comment_id')
    return if target

    message.status = :failed
    message.content_attributes[:external_error] = 'Instagram comment reply target is invalid or missing.'
  end

  def selected_instagram_comment
    unless @in_reply_to.nil?
      return unless valid_internal_reply_id?

      return conversation.messages.find_by(id: @in_reply_to)
    end

    unless @in_reply_to_external_id.nil?
      return unless @in_reply_to_external_id.is_a?(String) && @in_reply_to_external_id.present?

      return conversation.messages.find_by(source_id: @in_reply_to_external_id)
    end

    latest_instagram_comment
  end

  def valid_internal_reply_id?
    (@in_reply_to.is_a?(Integer) || @in_reply_to.is_a?(String)) && @in_reply_to.to_s.match?(/\A[1-9]\d*\z/)
  end

  def latest_instagram_comment
    latest_incoming = conversation.messages.incoming.where(private: false)
                                  .where(created_at: ..(message.created_at || Time.current))
                                  .reorder(created_at: :desc, id: :desc)
                                  .first
    latest_incoming if latest_incoming&.content_attributes&.dig('type') == 'instagram_comment'
  end

  def valid_instagram_comment?(target)
    target&.incoming? && !target.private? && target.inbox_id == message.inbox_id && target.account_id == message.account_id &&
      instagram_comment_metadata_matches?(target)
  end

  def instagram_comment_metadata_matches?(target)
    target.content_attributes['type'] == 'instagram_comment' && target.source_id.present? &&
      target.content_attributes['instagram_comment_id'] == target.source_id &&
      target.content_attributes['instagram_media_id'].present? &&
      target.content_attributes['instagram_media_id'] == conversation.additional_attributes['instagram_media_id']
  end

  def set_in_reply_to_attribute
    @message.content_attributes[:in_reply_to_external_id] = in_reply_to_external_id
    @message.content_attributes[:in_reply_to] = in_reply_to_message.try(:id)
  end

  # Incoming messages keep the provider's id when the quoted message lives in another conversation.
  # Outgoing messages drop it, because senders forward it to the provider as reply context.
  def in_reply_to_external_id
    return in_reply_to_message&.source_id || @in_reply_to_external_id if @message.incoming?

    in_reply_to_message.try(:source_id)
  end

  def in_reply_to_message
    return conversation.messages.find_by(id: @in_reply_to) if @in_reply_to.present?

    return conversation.messages.find_by(source_id: @in_reply_to_external_id) if @in_reply_to_external_id

    nil
  end
end
