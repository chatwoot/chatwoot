class ZaloOa::SharedInfoService
  pattr_initialize [:inbox!, :params!]

  def perform
    return if user_id.blank?

    contact_inbox = inbox.contact_inboxes.find_by(source_id: user_id)
    return if contact_inbox.blank?

    # Linking first can merge in the contact that owns this phone, which the update below then keeps.
    phone = shared_info[:phone_number]
    ZaloOa::Zbs::ReplyLinker.new(inbox: inbox, user_id: user_id, phone: phone).perform if phone.present?
    contact_inbox.reload.contact.update!(contact_attributes)
  end

  private

  def user_id
    params.dig(:sender, :id).to_s
  end

  def contact_attributes
    info = shared_info
    attributes = {}
    attributes[:name] = info[:name] if info[:name].present?
    phone_number = normalized_phone_number(info[:phone_number])
    attributes[:phone_number] = phone_number if phone_number
    address = [info[:address], info[:district], info[:city]].compact_blank.join(', ')
    attributes[:location] = address if address.present?
    attributes
  end

  # Zalo shares Vietnamese numbers as 84xxxxxxxxx; contacts store E.164.
  def normalized_phone_number(raw)
    return if raw.blank?

    vietnamese = ZaloOa::Zbs::SendTemplateService.normalize_phone(raw)
    return "+#{vietnamese}" if vietnamese

    raw if raw.match?(/\A\+[1-9]\d{1,14}\z/)
  end

  def shared_info
    info = params[:info] || params.dig(:message, :info) || params[:shared_info] || params.dig(:data, :shared_info) || params.dig(:data, :info) || params[:data]
    info = info.with_indifferent_access if info.respond_to?(:with_indifferent_access)
    {
      name: info&.[](:name).presence || info&.[](:display_name).presence,
      phone_number: info&.[](:phone).presence || info&.[](:phone_number).presence,
      address: info&.[](:address),
      city: info&.[](:city),
      district: info&.[](:district)
    }
  end
end
