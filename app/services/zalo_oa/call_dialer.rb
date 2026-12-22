# Picks how an agent calls the customer of a Zalo OA conversation through the company PBX, and builds the
# number the agent's softphone dials. The PBX routes `zalo-<OAID>-<callee>` to the Zalo Cloud Connect
# gateway with the OAID as caller. Zalo lets the OA call the customer's Zalo user id when they interacted
# with the OA in the last 30 days, and their phone number only after they allowed calls (ZaloOa::CallConsent).
class ZaloOa::CallDialer
  INTERACTION_WINDOW = 30.days

  pattr_initialize [:conversation!]

  def perform
    return { dial_string: dial_string(user_id) } if recently_interacted?
    return { reason: 'no_phone' } if contact.phone_number.blank?

    consent = ZaloOa::CallConsent.new(inbox: inbox, contact: contact).status
    return { reason: 'consent_required', consent: consent } unless consent[:status] == 'allowed'

    { dial_string: dial_string("0#{ZaloOa::Zbs::SendTemplateService.normalize_phone(contact.phone_number).delete_prefix('84')}") }
  end

  private

  delegate :inbox, :contact, to: :conversation

  # Contacts reached first by a ZBS template have a `zbs:<phone>` contact inbox instead of a Zalo user id.
  def user_id
    source_id = conversation.contact_inbox.source_id
    source_id unless source_id.start_with?('zbs:')
  end

  def recently_interacted?
    return false if user_id.blank?

    last_interaction = ZaloOa::Client.fetch_user_profile(inbox.channel.valid_access_token, user_id)&.dig(:last_interaction_date)
    last_interaction.present? && Date.strptime(last_interaction, '%d/%m/%Y') >= INTERACTION_WINDOW.ago.to_date
  end

  def dial_string(callee)
    "zalo-#{inbox.channel.oa_id}-#{callee}"
  end
end
