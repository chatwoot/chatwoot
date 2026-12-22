class Api::V1::Accounts::Inboxes::ZbsMessagesController < Api::V1::Accounts::BaseController
  before_action :fetch_inbox

  rescue_from(ZaloOa::Zbs::SendTemplateService::InvalidRequest) { |error| render_could_not_create_error(error.message) }

  # Agents pass contact_id. External systems such as a CRM pass phone_number (and optionally name):
  # the contact with that number is used, or created when the account has none.
  def create
    message = ZaloOa::Zbs::SendTemplateService.new(
      inbox: @inbox,
      contact: contact,
      template_id: params.require(:template_id),
      template_data: params.fetch(:template_data, {}).permit!.to_h,
      sender: Current.user
    ).perform
    render json: { message_id: message.id, conversation_id: message.conversation.display_id }, status: :created
  end

  private

  def fetch_inbox
    @inbox = Current.account.inboxes.where(channel_type: 'Channel::ZaloOa').find(params[:inbox_id])
    authorize @inbox, :show?
  end

  def contact
    return Current.account.contacts.find(params[:contact_id]) if params[:contact_id].present?

    phone = ZaloOa::Zbs::SendTemplateService.normalize_phone(params.require(:phone_number))
    if phone.nil?
      raise ZaloOa::Zbs::SendTemplateService::InvalidRequest,
            I18n.t('errors.zalo_oa.zbs.phone_invalid', phone: params[:phone_number])
    end

    Current.account.contacts.find_or_create_by!(phone_number: "+#{phone}") { |new_contact| new_contact.name = params[:name].presence }
  end
end
