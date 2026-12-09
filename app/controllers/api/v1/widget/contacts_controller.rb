class Api::V1::Widget::ContactsController < Api::V1::Widget::BaseController
  include WidgetHelper

  before_action :validate_hmac, only: [:set_user]
  before_action :validate_hmac_for_identified_update, only: [:update]
  # The hash checks run first. A wrong hash gets the hash error and does not learn whether the contact has verified values.
  before_action :refuse_contact_with_verified_values, only: [:set_user, :update]

  def show; end

  def update
    identify_contact(@contact)
  end

  def set_user
    contact = nil

    if a_different_contact?
      @contact_inbox, @widget_auth_token = build_contact_inbox_with_token(@web_widget)
      contact = @contact_inbox.contact
    else
      contact = @contact
    end

    @contact_inbox.update(hmac_verified: true) if should_verify_hmac?

    identify_contact(contact)
  end

  # TODO : clean up this with proper routes delete contacts/custom_attributes
  def destroy_custom_attributes
    @contact.custom_attributes = @contact.custom_attributes.excluding(params[:custom_attributes])
    @contact.save!
    render :update
  end

  private

  def identify_contact(contact)
    contact_identify_action = ContactIdentifyAction.new(
      contact: contact,
      params: permitted_params.to_h.deep_symbolize_keys,
      contact_inbox: @contact_inbox,
      discard_invalid_attrs: true
    )
    @contact = contact_identify_action.perform
  end

  def a_different_contact?
    @contact.identifier.present? && @contact.identifier != permitted_params[:identifier]
  end

  # The plain update endpoint is also used for anonymous prechat updates
  # (name/email/phone/custom_attributes with no identifier), which must keep
  # working on hmac_mandatory inboxes. Only the identity-binding path, where an
  # identifier is supplied and the contact can be rebound, requires HMAC.
  def validate_hmac_for_identified_update
    return if params[:identifier].blank?

    validate_hmac
  end

  # Only a signed token can identify a contact that has a verified value. A legacy request that would land on such a
  # contact is refused before anything is written. The error code tells the page to send a token.
  # An update without an identifier comes from the pre-chat form. Its email or phone join stays as it is.
  def refuse_contact_with_verified_values
    return if action_name == 'update' && params[:identifier].blank?
    return unless lands_on_contact_with_verified_values?

    render json: { error: I18n.t('errors.contact_identity.token_required'), error_code: ContactIdentity::ErrorCodes::IDENTITY_TOKEN_REQUIRED },
           status: :unauthorized
  end

  # The request lands on the contact that holds its identifier. It also lands on the session's own contact,
  # unless set_user moves the session to a new contact first. An update never moves the session.
  def lands_on_contact_with_verified_values?
    return true if @web_widget.account.contacts.identifier_holder_has_verified_value?(params[:identifier])

    stays_on_session_contact = action_name == 'update' || !a_different_contact?
    stays_on_session_contact && @contact.any_attribute_verified?
  end

  def validate_hmac
    return unless should_verify_hmac?

    render json: { error: 'HMAC failed: Invalid Identifier Hash Provided' }, status: :unauthorized unless identity_proof.verified?
  end

  def should_verify_hmac?
    return false if identity_proof.none? && !@web_widget.hmac_mandatory

    # Taking an extra caution that the hmac is triggered whenever identifier is present
    return false if params[:custom_attributes].present? && params[:identifier].blank?

    true
  end

  def identity_proof
    @identity_proof ||= ContactIdentity::Verifier.new(channel: @web_widget, identifier: params[:identifier], params: params).perform
  end

  def permitted_params
    params.permit(:website_token, :identifier, :identifier_hash, :email, :name, :avatar_url, :phone_number, custom_attributes: {},
                                                                                                            additional_attributes: {})
  end
end
