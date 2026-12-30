class Api::V1::Widget::MessagesController < Api::V1::Widget::BaseController
  before_action :prevent_reply_to_resolved_conversation, only: [:create]
  before_action :set_conversation, only: [:create]
  before_action :set_message, only: [:update]
  before_action :prevent_expired_csat_survey_update, only: [:update]

  def index
    @messages = conversation.nil? ? [] : message_finder.perform
  end

  def create
    @message = conversation.messages.new(message_params)
    build_attachment
    @message.save!
  end

  def update
    if @message.content_type == 'input_email'
      @message.update!(submitted_email: contact_email)
      @contact = ContactIdentifyAction.new(
        contact: @contact,
        params: { email: contact_email, name: contact_name },
        contact_inbox: @contact_inbox,
        retain_original_contact_name: true
      ).perform
    else
      @message.update!(message_update_params[:message])
    end
  rescue StandardError => e
    render json: { error: @contact.errors, message: e.message }.to_json, status: :internal_server_error
  end

  private

  def build_attachment
    return if params[:message][:attachments].blank?

    params[:message][:attachments].each do |uploaded_attachment|
      attachment = @message.attachments.new(
        account_id: @message.account_id,
        file: uploaded_attachment
      )

      attachment.file_type = if uploaded_attachment.is_a?(String)
                               helpers.file_type_by_signed_id(uploaded_attachment)
                             else
                               helpers.file_type(uploaded_attachment&.content_type)
                             end
    end
  end

  # Hiding the reply box does not stop requests reaching this endpoint, so the setting is
  # enforced here.
  def prevent_reply_to_resolved_conversation
    return unless conversation&.resolved?
    return if inbox.allow_messages_after_resolved

    render json: { error: I18n.t('errors.conversations.resolved') }, status: :forbidden
  end

  def prevent_expired_csat_survey_update
    return unless @message.csat_survey_expired?

    error = I18n.t('errors.csat_survey.expired', count: @message.inbox.csat_response_window_days)
    render json: { error: error, error_code: 'csat_survey_expired' }, status: :unprocessable_entity
  end

  def set_conversation
    return if conversation.present?

    @conversation = create_conversation
    apply_labels if permitted_params[:labels].present?
  end

  def apply_labels
    valid_labels = inbox.account.labels.where(title: permitted_params[:labels]).pluck(:title)
    @conversation.update_labels(valid_labels) if valid_labels.present?
  end

  def message_finder_params
    {
      filter_internal_messages: true,
      before: permitted_params[:before],
      after: permitted_params[:after]
    }
  end

  def message_finder
    @message_finder ||= MessageFinder.new(conversation, message_finder_params)
  end

  def message_update_params
    params.permit(message: [{ submitted_values: [:name, :title, :value, { csat_survey_response: [:feedback_message, :rating] }] }])
  end

  def permitted_params
    # timestamp parameter is used in create conversation method
    # custom_attributes and labels are applied when a new conversation is created alongside the first message
    params.permit(
      :id, :before, :after, :website_token,
      contact: [:name, :email],
      message: [:content, :referer_url, :timestamp, :echo_id, :reply_to],
      custom_attributes: {},
      labels: []
    )
  end

  def set_message
    # `conversation.messages.find` would be simpler, but `conversation` is `conversations.last`,
    # which means a visitor with more than one open thread could not edit a message in any
    # but their most recent one. Scoping across all of the visitor's conversations keeps the
    # happy path correct for that future multi-conversation widget flow.
    @message = Message.where(conversation_id: conversations.select(:id)).awaiting_contact_input.find(permitted_params[:id])
  end
end
