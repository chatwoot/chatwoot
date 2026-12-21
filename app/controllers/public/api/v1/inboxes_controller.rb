class Public::Api::V1::InboxesController < PublicController
  before_action :set_inbox_channel
  before_action :set_contact_inbox
  before_action :enforce_hmac_mandatory
  before_action :set_conversation

  def show
    @inbox_channel = ::Channel::Api.find_by!(identifier: params[:id])
  end

  private

  def set_inbox_channel
    return if params[:inbox_id].blank?

    @inbox_channel = ::Channel::Api.find_by!(identifier: params[:inbox_id])
  end

  def set_contact_inbox
    return if params[:contact_id].blank?

    @contact_inbox = @inbox_channel.inbox.contact_inboxes.find_by!(source_id: params[:contact_id])
  end

  # Covers every route nested under contacts/:contact_id (conversations, messages, ...):
  # Inboxes::ContactsController enforces HMAC for its own show/update/create actions
  # itself (it resolves @contact_inbox from :id, not :contact_id, so this before_action
  # is a no-op there). Without this, an hmac_mandatory API inbox's identity-validation
  # control only covered the contacts endpoints; conversations/messages for a contact
  # that was never HMAC-verified were readable and writable by anyone who knew its
  # source_id.
  def enforce_hmac_mandatory
    return if @contact_inbox.blank?
    return unless @inbox_channel.hmac_mandatory
    return if @contact_inbox.hmac_verified?

    unless valid_hmac?
      render json: { error: 'HMAC failed: Invalid Identifier Hash Provided' }, status: :unauthorized
      return
    end

    @contact_inbox.update(hmac_verified: true)
  end

  def valid_hmac?
    return false if params[:identifier_hash].blank?

    expected_hash = OpenSSL::HMAC.hexdigest('sha256', @inbox_channel.hmac_token, params[:identifier].to_s)
    identifier_hash = params[:identifier_hash].to_s
    return false unless identifier_hash.bytesize == expected_hash.bytesize

    ActiveSupport::SecurityUtils.secure_compare(identifier_hash, expected_hash)
  end

  def set_conversation
    return if params[:conversation_id].blank?

    @conversation = if @contact_inbox.hmac_verified?
                      @contact_inbox.contact.conversations.find_by!(display_id: params[:conversation_id])
                    else
                      @contact_inbox.conversations.find_by!(display_id: params[:conversation_id])
                    end
  end
end
