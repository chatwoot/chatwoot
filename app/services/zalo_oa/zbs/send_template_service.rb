# Records a ZBS template message as an outgoing message in the contact's Zalo OA conversation.
# Delivery itself runs through the normal SendReplyJob -> ZaloOa::SendOnZaloOaService path, which
# sees the `zbs` content attributes and calls the ZBS send API instead of the CS message API.
class ZaloOa::Zbs::SendTemplateService
  class InvalidRequest < StandardError; end

  # ZBS sends to the phone number linked to the customer's Zalo account, in 84xxxxxxxxx form.
  PHONE_FORMAT = /\A84\d{9}\z/

  pattr_initialize [:inbox!, :contact!, :template_id!, :template_data!, :sender, :campaign]

  # Returns the number in Zalo's 84xxxxxxxxx form, or nil when it is not a Vietnamese mobile number.
  def self.normalize_phone(raw)
    digits = raw.to_s.gsub(/\D/, '').sub(/\A0/, '84')
    digits if PHONE_FORMAT.match?(digits)
  end

  def perform
    @phone = normalized_phone
    template = find_template
    data = template_data.to_h.stringify_keys.slice(*template['params'].pluck('name'))
    conversation.messages.create!(
      account_id: inbox.account_id,
      inbox_id: inbox.id,
      message_type: :outgoing,
      sender: sender,
      content: render_content(template, data),
      content_attributes: { 'zbs' => zbs_attributes(template, data) },
      additional_attributes: campaign ? { 'campaign_id' => campaign.id } : {}
    )
  end

  private

  attr_reader :phone

  def normalized_phone
    raise InvalidRequest, I18n.t('errors.zalo_oa.zbs.phone_missing') if contact.phone_number.blank?

    self.class.normalize_phone(contact.phone_number) ||
      raise(InvalidRequest, I18n.t('errors.zalo_oa.zbs.phone_invalid', phone: contact.phone_number))
  end

  # Customers found through Zalo already have a contact inbox keyed by their Zalo user id; reuse it so
  # the template lands in the conversation the agent already knows. A contact only known by phone gets
  # a `zbs:<phone>` contact inbox, since ZBS addresses the customer by phone rather than user id.
  def contact_inbox
    @contact_inbox ||= contact.contact_inboxes.where(inbox: inbox).order(:created_at).last ||
                       ContactInbox.create!(contact: contact, inbox: inbox, source_id: "zbs:#{phone}")
  end

  def conversation
    scope = contact_inbox.conversations
    scope = scope.where.not(status: :resolved) unless inbox.lock_to_single_conversation
    scope.last || Conversation.create!(
      account_id: inbox.account_id,
      inbox_id: inbox.id,
      contact_id: contact.id,
      contact_inbox_id: contact_inbox.id,
      campaign_id: campaign&.id
    )
  end

  def find_template
    template = inbox.channel.zbs_templates.find { |item| item['id'] == template_id.to_s }
    raise InvalidRequest, I18n.t('errors.zalo_oa.zbs.template_not_found') if template.nil?

    template
  end

  def zbs_attributes(template, data)
    {
      'template_id' => template['id'],
      'template_name' => template['name'],
      'template_data' => data,
      'phone' => phone,
      'price' => template['price'],
      'tracking_id' => SecureRandom.hex(16)
    }
  end

  def render_content(template, data)
    (["ZBS · #{template['name']}"] + data.map { |name, value| "#{name}: #{value}" }).join("\n")
  end
end
