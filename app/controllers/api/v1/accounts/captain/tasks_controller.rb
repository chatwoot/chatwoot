class Api::V1::Accounts::Captain::TasksController < Api::V1::Accounts::BaseController
  before_action :check_authorization
  before_action :authorize_conversation

  def rewrite
    result = Captain::RewriteService.new(
      account: Current.account,
      content: params[:content],
      operation: params[:operation],
      conversation_display_id: params[:conversation_display_id],
      private_note: params[:private_note] == true
    ).perform

    render_result(result)
  end

  def summarize
    result = Captain::SummaryService.new(
      account: Current.account,
      conversation_display_id: params[:conversation_display_id]
    ).perform

    render_result(result)
  end

  def reply_suggestion
    return enqueue_reply_suggestion if async_reply_suggestion?

    result = Captain::ReplySuggestionService.new(
      account: Current.account,
      conversation_display_id: params[:conversation_display_id],
      user: Current.user,
      agent_reply: false
    ).perform

    render_result(result)
  end

  def reply_draft
    return render json: { message: nil } unless Current.account.feature_enabled?(Captain::ReplySuggestionService::AGENT_REPLY_FEATURE)

    store = Captain::ReplyDraftStore.new(conversation: @conversation, user: Current.user)
    customer_message = store.waiting_customer_message
    return render json: { message: nil } if customer_message.blank?

    request_id = SecureRandom.uuid
    enqueue_reply_suggestion_job(request_id, customer_message.id) if store.start(customer_message.id, request_id)
    render_reply_draft(store.read(customer_message.id))
  end

  def dismiss_reply_draft
    customer_message = @conversation.messages.incoming.find(params[:customer_message_id])
    Captain::ReplyDraftStore.new(conversation: @conversation, user: Current.user).mark_handled(customer_message.id)
    head :ok
  end

  def follow_up
    result = Captain::FollowUpService.new(
      account: Current.account,
      follow_up_context: params[:follow_up_context]&.to_unsafe_h,
      user_message: params[:message],
      conversation_display_id: params[:conversation_display_id],
      private_note: params[:private_note] == true
    ).perform

    render_result(result)
  end

  private

  def authorize_conversation
    return if params[:conversation_display_id].blank? && %w[rewrite follow_up].include?(action_name)

    @conversation = Current.account.conversations.find_by!(display_id: params[:conversation_display_id])
    authorize @conversation, :show?
  end

  def async_reply_suggestion?
    ActiveModel::Type::Boolean.new.cast(params[:async]) &&
      Current.account.feature_enabled?(Captain::ReplySuggestionService::AGENT_REPLY_FEATURE)
  end

  def enqueue_reply_suggestion
    request_id = SecureRandom.uuid
    enqueue_reply_suggestion_job(request_id, nil)
    render json: { request_id: request_id }, status: :accepted
  end

  def enqueue_reply_suggestion_job(request_id, draft_customer_message_id)
    Captain::ReplySuggestionJob.perform_later(
      account: Current.account,
      user: Current.user,
      conversation_display_id: @conversation.display_id,
      request_id: request_id,
      draft_customer_message_id: draft_customer_message_id
    )
  end

  def render_reply_draft(record)
    case record&.dig(:status)
    when Captain::ReplyDraftStore::PENDING
      render json: { request_id: record[:request_id] }, status: :accepted
    when Captain::ReplyDraftStore::READY
      render_result(record[:draft])
    else
      render json: { message: nil }
    end
  end

  def render_result(result)
    if result.nil?
      render json: { message: nil }
    elsif result[:error]
      render json: { error: result[:error] }, status: :unprocessable_content
    else
      message = result.key?(:no_reply_reason) ? result[:message].to_s : result[:message]
      response_data = { message: message }
      response_data[:follow_up_context] = result[:follow_up_context] if result[:follow_up_context]
      response_data[:no_reply_reason] = result[:no_reply_reason] if result.key?(:no_reply_reason)
      response_data[:note_for_agent] = result[:note_for_agent] if result[:note_for_agent].present?
      render json: response_data
    end
  end

  def check_authorization
    authorize(:'captain/tasks')
  end
end

Api::V1::Accounts::Captain::TasksController.prepend_mod_with('Api::V1::Accounts::Captain::TasksController')
