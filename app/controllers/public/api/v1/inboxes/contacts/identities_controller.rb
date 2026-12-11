# Identifies a client API session from a token that the business signed.
# The HMAC path in Inboxes::ContactsController is separate, so it can be deleted on its own.
class Public::Api::V1::Inboxes::Contacts::IdentitiesController < Public::Api::V1::InboxesController
  # This endpoint accepts a signed token only.
  TOKEN_STRATEGIES = [ContactIdentity::Strategies::JwtStrategy].freeze

  def create
    proof = ContactIdentity::Verifier.new(channel: @inbox_channel, identifier: nil, params: params, strategies: TOKEN_STRATEGIES).perform
    return render_invalid_identity_token unless proof.verified?

    @contact_inbox = session_for(proof.identifier)
    @contact = ContactIdentity::VerifiedIdentifyAction.new(
      contact_inbox: @contact_inbox,
      source: VerifiableAttributes::SOURCE_JWT,
      identifier: proof.identifier,
      **proof.attributes.symbolize_keys
    ).perform
  end

  private

  # The shared render_unauthorized sends only a message. A client matches on the error code to fetch a fresh token.
  def render_invalid_identity_token
    render json: { error: I18n.t('errors.contact_identity.invalid_token'), error_code: ContactIdentity::ErrorCodes::INVALID_IDENTITY_TOKEN },
           status: :unauthorized
  end

  # The builder finds the session of the source id in this inbox, as contact create does.
  # It creates the session with that source id when the inbox has none, and with a new one when no source id is sent.
  def session_for(identifier)
    # The session builder returns no session for a blank source id, so a blank one counts as none.
    contact_inbox = build_session(params[:source_id].presence)
    contact = contact_inbox.contact
    # Contacts with different identifiers never merge. The client gets a new session with its own source id.
    return build_session(nil) if contact.identifier.present? && contact.identifier != identifier

    contact_inbox
  end

  def build_session(source_id)
    ContactInboxWithContactBuilder.new(source_id: source_id, inbox: @inbox_channel.inbox, contact_attributes: {}).perform
  end
end
