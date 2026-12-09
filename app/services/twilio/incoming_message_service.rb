class Twilio::IncomingMessageService
  include ::FileTypeHelper
  include ::Twilio::WhatsappIdentifierHelper
  include ::Twilio::ReferralParamsHelper
  include ::Twilio::IncomingMessageDeduplication

  pattr_initialize [:params!]

  def self.find_channel(params)
    channel = ::Channel::TwilioSms.find_by(messaging_service_sid: params[:MessagingServiceSid]) if params[:MessagingServiceSid].present?
    return channel if channel.present? || params[:AccountSid].blank? || params[:To].blank?

    ::Channel::TwilioSms.find_by(account_sid: params[:AccountSid], phone_number: params[:To])
  end

  def perform
    return if twilio_channel.blank?
    return if message_already_received?

    # Media is downloaded before the transaction, so no transaction stays open across Twilio's media retries.
    media_files = download_media_files
    store_once { create_message(media_files) }
  end

  private

  def create_message(media_files)
    set_contact
    set_conversation
    @message = @conversation.messages.build(
      content: message_body,
      account_id: @inbox.account_id,
      inbox_id: @inbox.id,
      message_type: :incoming,
      sender: @contact,
      source_id: message_sid,
      content_attributes: message_content_attributes.merge(in_reply_to_external_id: params[:OriginalRepliedMessageSid].presence).compact
    )
    attach_files(media_files)
    attach_location if location_message?
    @message.save!
  end

  def twilio_channel
    @twilio_channel ||= self.class.find_channel(params)
    log_channel_not_found if @twilio_channel.blank?
    @twilio_channel
  end

  def log_channel_not_found
    Rails.logger.warn(
      '[TWILIO] Incoming message channel lookup failed ' \
      "account_sid=#{params[:AccountSid]} " \
      "to=#{params[:To]} " \
      "messaging_service_sid=#{params[:MessagingServiceSid]} " \
      "sms_sid=#{params[:SmsSid]}"
    )
  end

  def inbox
    @inbox ||= twilio_channel.inbox
  end

  def account
    @account ||= inbox.account
  end

  # Twilio WhatsApp phone payloads arrive as `whatsapp:+E164`. BSUID-only
  # payloads use `whatsapp:<BSUID>` in `From`, so this intentionally returns
  # nil when `From` is not phone-shaped.
  def phone_number
    return params[:From] if twilio_channel.sms?
    return unless twilio_whatsapp_phone_source?

    params[:From].gsub('whatsapp:', '')
  end

  # Keep Twilio WhatsApp source ids in Twilio's native shape. Phone messages use
  # `whatsapp:+E164`; BSUID-only messages fall back to `whatsapp:<BSUID>`.
  def normalized_phone_number
    return phone_number unless twilio_channel.whatsapp?

    twilio_whatsapp_primary_source_id
  end

  def formatted_phone_number
    return if phone_number.blank?

    TelephoneNumber.parse(phone_number).international_number
  end

  def message_body
    params[:Body]&.delete("\u0000")
  end

  def set_contact
    source_id = twilio_channel.whatsapp? ? normalized_phone_number : params[:From]
    @contact_inbox = twilio_contact_inbox(source_id)
    @contact = @contact_inbox.contact
    update_twilio_whatsapp_identifiers

    # Update existing contact name if ProfileName is available and current name is just phone number
    update_contact_name_if_needed
  end

  def conversation_params
    {
      account_id: @inbox.account_id,
      inbox_id: @inbox.id,
      contact_id: @contact.id,
      contact_inbox_id: @contact_inbox.id,
      additional_attributes: additional_attributes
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
      name: contact_name,
      phone_number: phone_number.presence,
      additional_attributes: additional_attributes, phone_number_candidates: twilio_whatsapp_phone_number_candidates
    }
  end

  def contact_name
    params[:ProfileName].presence || formatted_phone_number || twilio_whatsapp_display_identifier || params[:From]
  end

  def additional_attributes
    if twilio_channel.sms?
      {
        from_zip_code: params[:FromZip],
        from_country: params[:FromCountry],
        from_state: params[:FromState]
      }
    else
      {}
    end
  end

  def download_media_files
    Array.new(params[:NumMedia].to_i) { |media_index| download_media_file(media_index) }.compact
  end

  def download_media_file(media_index)
    media_url = params[:"MediaUrl#{media_index}"]
    return if media_url.blank?

    Twilio::MediaDownloadService.new(
      channel: twilio_channel,
      media_url: media_url,
      message_sid: message_sid,
      media_index: media_index,
      retry_delays: media_retry_delays
    ).perform
  end

  def attach_files(media_files)
    media_files.each do |attachment_file|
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
  end

  def media_retry_delays
    @media_retry_delays ||= Twilio::MediaDownloadService::RETRY_DELAYS.dup
  end

  def location_message?
    params[:MessageType] == 'location' && params[:Latitude].present? && params[:Longitude].present?
  end

  def attach_location
    @message.attachments.new(
      account_id: @message.account_id,
      file_type: :location,
      coordinates_lat: params[:Latitude].to_f,
      coordinates_long: params[:Longitude].to_f
    )
  end

  def update_contact_name_if_needed
    return if params[:ProfileName].blank?
    return if @contact.name == params[:ProfileName]

    # Only update if current name exactly matches a phone number candidate
    return unless contact_name_matches_phone_number?

    @contact.update!(name: params[:ProfileName])
  end

  def contact_name_matches_phone_number?
    return false if phone_number.blank?

    phone_name_candidates.include?(@contact.name)
  end

  def phone_name_candidates
    [phone_number, formatted_phone_number, *formatted_twilio_whatsapp_phone_number_candidates].compact_blank.uniq
  end

  def formatted_twilio_whatsapp_phone_number_candidates
    Array(twilio_whatsapp_phone_number_candidates).flat_map do |candidate|
      [candidate, TelephoneNumber.parse(candidate).international_number]
    end
  end
end
