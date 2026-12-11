class Public::Api::V1::InboxesController < PublicController
  # On an inbox that requires identity validation, a signed token in this header can take the place of the hash on a session request.
  # The token travels in a header so that it stays out of URL logs. The identify endpoint takes it in the POST body.
  IDENTITY_TOKEN_HEADER = 'X-Identity-Token'.freeze
  # The hash strategy is listed only so that the verifier refuses a request that sends both proofs.
  SESSION_TOKEN_STRATEGIES = [
    ContactIdentity::Strategies::JwtStrategy,
    ContactIdentity::Strategies::HmacStrategy
  ].freeze

  before_action :set_inbox_channel
  before_action :set_contact_inbox
  before_action :ensure_hmac_verified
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

  def ensure_hmac_verified
    return if @contact_inbox.blank? || !@inbox_channel.hmac_mandatory
    return ensure_valid_session_identity_token if session_identity_token.present?
    return if valid_contact_identifier_hash?

    render_unauthorized('HMAC failed: Invalid Identifier Hash Provided')
  end

  # A request param is not read here. A token sent only as a param follows the hash path.
  def session_identity_token
    request.headers[IDENTITY_TOKEN_HEADER]
  end

  def valid_contact_identifier_hash?
    identifier = @contact_inbox.contact.identifier
    return false if identifier.blank?

    ContactIdentity::Verifier.new(channel: @inbox_channel, identifier: identifier, params: params).perform.verified?
  end

  # The token only lets this request through. The identify endpoint is the one that verifies a session and writes contact values.
  # The token must carry the identifier of the session's contact. A verified token never carries a blank one,
  # so a contact without an identifier cannot pass.
  def ensure_valid_session_identity_token
    # The token strategy reads identity_token, so the header value goes under that key.
    # The hash goes along so that the verifier refuses a request that sends both proofs.
    proofs = { identity_token: session_identity_token, identifier_hash: params[:identifier_hash] }
    proof = ContactIdentity::Verifier.new(channel: @inbox_channel, identifier: nil, params: proofs, strategies: SESSION_TOKEN_STRATEGIES).perform
    return if proof.verified? && proof.identifier == @contact_inbox.contact.identifier

    render_invalid_identity_token
  end

  # The shared render_unauthorized sends only a message. A client matches on the error code to fetch a fresh token.
  def render_invalid_identity_token
    render json: { error: I18n.t('errors.contact_identity.invalid_token'), error_code: ContactIdentity::ErrorCodes::INVALID_IDENTITY_TOKEN },
           status: :unauthorized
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
