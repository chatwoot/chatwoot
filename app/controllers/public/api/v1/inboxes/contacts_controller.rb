class Public::Api::V1::Inboxes::ContactsController < Public::Api::V1::InboxesController
  before_action :contact_inbox, except: [:create]
  before_action :process_hmac

  def show; end

  def create
    source_id = params[:source_id] || SecureRandom.uuid
    @contact_inbox = ::ContactInboxWithContactBuilder.new(
      source_id: source_id,
      inbox: @inbox_channel.inbox,
      contact_attributes: new_session_contact_attributes
    ).perform
  end

  def update
    contact_identify_action = ContactIdentifyAction.new(
      contact: @contact_inbox.contact,
      params: permitted_params.to_h.deep_symbolize_keys.except(:identifier),
      contact_inbox: @contact_inbox
    )
    contact_identify_action.perform
    @contact_inbox.reload
  end

  private

  def contact_inbox
    @contact_inbox = @inbox_channel.inbox.contact_inboxes.find_by!(source_id: params[:id])
  end

  def process_hmac
    return ensure_hmac_verified if session_token_request?
    return if identity_proof.none? && !@inbox_channel.hmac_mandatory
    return render_unauthorized('HMAC failed: Invalid Identifier Hash Provided') unless valid_hmac?

    # Only a signed token proves the identity of a contact that has a verified value. A valid hash leaves the flag as it is.
    @contact_inbox.update(hmac_verified: true) if @contact_inbox.present? && !@contact_inbox.contact.any_attribute_verified?
  end

  # A signed token in the header takes the place of the hash on show and update, as on the other session requests.
  # The inherited filter skips them, because this controller loads their session after it runs.
  # Contact create keeps the hash path even when contact_id names a session. The base controller loads that session on create too.
  # Inboxes that do not require identity validation keep the hash path, which ignores the token.
  def session_token_request?
    action_name != 'create' && session_identity_token.present? && @inbox_channel.hmac_mandatory
  end

  # A session can read the details of its contact. This endpoint takes no signed token.
  # So it never adds a session to a contact that has a verified value.
  # A value that leads to such a contact is left out. The builder then finds a contact through the other values or creates one.
  def new_session_contact_attributes
    attributes = permitted_params.except(:identifier_hash)
    attributes.except(*attributes_held_by_contacts_with_verified_values(attributes))
  end

  # These lookups mirror ContactInboxWithContactBuilder#find_contact for the values this endpoint accepts.
  # Change them together. The request spec for contacts with verified values compares the two on fixed values only.
  # It does not catch a builder change that matches new forms of a value.
  def attributes_held_by_contacts_with_verified_values(attributes)
    contacts = @inbox_channel.inbox.account.contacts
    holders = {
      identifier: attributes[:identifier].present? && contacts.find_by(identifier: attributes[:identifier]),
      email: attributes[:email].present? && contacts.from_email(attributes[:email]),
      phone_number: attributes[:phone_number].present? && contacts.find_by(phone_number: attributes[:phone_number])
    }
    holders.select { |_attribute, holder| holder.present? && holder.any_attribute_verified? }.keys
  end

  def valid_hmac?
    expected_identifier = hmac_identifier
    return false if expected_identifier.blank?
    return false unless params[:identifier].to_s == expected_identifier

    identity_proof.verified?
  end

  def identity_proof
    @identity_proof ||= ContactIdentity::Verifier.new(channel: @inbox_channel, identifier: hmac_identifier, params: params).perform
  end

  def hmac_identifier
    return params[:identifier].to_s if @contact_inbox.blank?

    @contact_inbox.contact.identifier.to_s
  end

  def permitted_params
    params.permit(:identifier, :identifier_hash, :email, :name, :avatar_url, :phone_number, custom_attributes: {})
  end
end
