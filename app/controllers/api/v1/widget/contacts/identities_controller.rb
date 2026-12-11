# Identifies the session's contact from a token that the business signed.
# The HMAC path in ContactsController#set_user is separate, so it can be deleted on its own.
class Api::V1::Widget::Contacts::IdentitiesController < Api::V1::Widget::BaseController
  include WidgetHelper

  # This endpoint accepts a signed token only.
  TOKEN_STRATEGIES = [ContactIdentity::Strategies::JwtStrategy].freeze

  def create
    proof = ContactIdentity::Verifier.new(channel: @web_widget, identifier: nil, params: params, strategies: TOKEN_STRATEGIES).perform
    return render_invalid_token unless proof.verified?

    move_session_from_other_identity(proof.identifier)
    @contact = ContactIdentity::VerifiedIdentifyAction.new(
      contact_inbox: @contact_inbox,
      source: VerifiableAttributes::SOURCE_JWT,
      identifier: proof.identifier,
      **proof.attributes.symbolize_keys
    ).perform
  end

  private

  # The shared render_unauthorized sends only a message. A page that listens for errors matches on the error code.
  def render_invalid_token
    render json: { error: I18n.t('errors.contact_identity.invalid_token'), error_code: ContactIdentity::ErrorCodes::INVALID_IDENTITY_TOKEN },
           status: :unauthorized
  end

  # Contacts with different identifiers never merge. The session moves to a new contact with its own session token.
  def move_session_from_other_identity(identifier)
    return unless @contact.identifier.present? && @contact.identifier != identifier

    @contact_inbox, @widget_auth_token = build_contact_inbox_with_token(@web_widget)
  end
end
