class Api::V1::Accounts::MessageStatusController < Api::V1::Accounts::BaseController
  MAX_IDS = 100

  def status
    ids = params.permit(ids: [])[:ids]

    if ids.blank? || ids.size > MAX_IDS
      render json: { error: I18n.t('errors.messages.status.invalid_ids', max: MAX_IDS) }, status: :unprocessable_entity
      return
    end

    messages = Current.account.messages.where(id: ids, inbox_id: Current.user.assigned_inboxes.select(:id))

    render json: { messages: messages.map { |message| { id: message.id, status: message.status } } }
  end
end
