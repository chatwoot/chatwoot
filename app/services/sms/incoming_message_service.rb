class Sms::IncomingMessageService
  include ::FileTypeHelper

  # Only the configured provider's own media host is sent the channel's API
  # credentials; any other host is still downloaded but without the Basic-auth
  # header, so an attacker-supplied `media` URL can no longer exfiltrate the
  # channel's Bandwidth credentials.
  BANDWIDTH_MEDIA_HOST_PATTERN = /\A([a-z0-9-]+\.)*bandwidth\.com\z/i

  pattr_initialize [:inbox!, :params!]

  def perform
    set_contact
    set_conversation
    @message = @conversation.messages.create!(
      content: params[:text],
      account_id: @inbox.account_id,
      inbox_id: @inbox.id,
      message_type: :incoming,
      sender: @contact,
      source_id: params[:id]
    )
    attach_files
    @message.save!
  end

  private

  def account
    @account ||= @inbox.account
  end

  def channel
    @channel ||= @inbox.channel
  end

  def phone_number
    params[:from]
  end

  def formatted_phone_number
    TelephoneNumber.parse(phone_number).international_number
  end

  def set_contact
    contact_inbox = ::ContactInboxWithContactBuilder.new(
      source_id: params[:from],
      inbox: @inbox,
      contact_attributes: contact_attributes
    ).perform

    @contact_inbox = contact_inbox
    @contact = contact_inbox.contact
  end

  def conversation_params
    {
      account_id: @inbox.account_id,
      inbox_id: @inbox.id,
      contact_id: @contact.id,
      contact_inbox_id: @contact_inbox.id
    }
  end

  def set_conversation
    # if lock to single conversation is disabled, we will create a new conversation if previous conversation is resolved
    @conversation = if @inbox.lock_to_single_conversation
                      @contact_inbox.conversations.last
                    else
                      @contact_inbox.conversations.where
                                    .not(status: :resolved).last
                    end
    return if @conversation

    @conversation = ::Conversation.create!(conversation_params)
  end

  def contact_attributes
    {
      name: formatted_phone_number,
      phone_number: phone_number
    }
  end

  def attach_files
    return if params[:media].blank?

    params[:media].each do |media_url|
      # we don't need to process this files since chatwoot doesn't support it
      next if media_url.end_with?('.smil', '.xml')

      attach_media(media_url)
    end
  end

  def attach_media(media_url)
    attachment_file = Down.download(media_url, **download_auth_options(media_url))

    @message.attachments.new(
      account_id: @message.account_id,
      file_type: file_type(attachment_file.content_type),
      file: {
        io: attachment_file,
        filename: attachment_file.original_filename,
        content_type: attachment_file.content_type
      }
    )
  end

  # Only attach the channel's Bandwidth API credentials when the media URL's
  # host is actually Bandwidth's; an attacker-controlled `media` URL (any other
  # host) is downloaded without credentials.
  def download_auth_options(media_url)
    return {} unless trusted_bandwidth_media_url?(media_url)

    { http_basic_authentication: [channel.provider_config['api_key'], channel.provider_config['api_secret']] }
  end

  def trusted_bandwidth_media_url?(media_url)
    uri = URI.parse(media_url)
    uri.is_a?(URI::HTTPS) && uri.userinfo.blank? && uri.host.to_s.match?(BANDWIDTH_MEDIA_HOST_PATTERN)
  rescue URI::InvalidURIError
    false
  end
end
