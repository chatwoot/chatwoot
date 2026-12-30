class Captain::Conversation::ResponseBuilderJob < ApplicationJob
  include Captain::Conversation::V2LifecycleEvents
  include Captain::Conversation::MessageBuilder
  include Captain::Conversation::ResponseLifecycleLogging

  MAX_MESSAGE_LENGTH = 10_000
  retry_on ActiveStorage::FileNotFoundError, attempts: 3, wait: 2.seconds
  retry_on Faraday::BadRequestError, attempts: 3, wait: 2.seconds

  def perform(conversation, assistant, responding_to_message_id = nil)
    @conversation = conversation
    @inbox = conversation.inbox
    @assistant = assistant
    @responding_to_message_id = responding_to_message_id

    @covering_handoff = covering_handoff?
    return log_non_pending unless @covering_handoff || conversation_pending?

    Current.executed_by = @assistant

    return log_pre_generation_discard if newer_customer_message_arrived?

    generate_response_with_v2
  rescue ActiveStorage::FileNotFoundError, Faraday::BadRequestError => e
    handle_error(e)
    raise e
  rescue StandardError => e
    handle_error(e)
  ensure
    Current.executed_by = nil
  end

  private

  delegate :account, :inbox, to: :@conversation

  def generate_response_with_v2
    runner_service = v2_runner_service
    message_history = Captain::Conversation::MessageHistoryBuilderService.new(conversation: @conversation).perform
    last_message_id = @conversation.messages.maximum(:id)
    @response = runner_service.generate_response(message_history: message_history)
    @run_result = runner_service.last_run_result

    @v2_handoff_tool_completed = runner_service.handoff_completed?
    @response_discarded = runner_service.response_discarded?
    return process_response if v2_handoff_tool_completed?
    return if @response_discarded || newer_customer_message_arrived?

    refund_prompt = Conversation.uncached { Captain::Stripe::RefundPrompt.shown_after(@conversation, last_message_id) }
    refund_prompt ? process_refund_prompt_response(refund_prompt) : process_response
  end

  def v2_runner_service
    run_options = Captain::Assistant::AgentRunnerService::RunOptions.new(
      responding_to_message_id: @responding_to_message_id
    )
    Captain::Assistant::AgentRunnerService.new(assistant: @assistant, conversation: @conversation, run_options: run_options)
  end

  def process_response
    # The V2 runner rescues its own generation errors and signals them via an error
    # response instead of raising, so the failure event must be emitted here — the
    # top-level handle_error path only sees exceptions raised outside the runner.
    record_v2_response_failure(@response['error_reason']) if v2_generation_errored?

    if v2_handoff_tool_fired? && !@covering_handoff
      process_v2_handoff_response
    elsif v2_generation_errored?
      process_error_handoff
    elsif conversation_pending? || covering_handoff?
      process_standard_response
    end
  end

  def process_standard_response
    message = nil
    ActiveRecord::Base.transaction do
      next if newer_customer_message_arrived?

      message = create_messages(preserve_waiting_since: @covering_handoff)
      Rails.logger.info("[CAPTAIN][ResponseBuilderJob] Incrementing response usage for #{account.id}")
      account.increment_response_usage
    end
    return unless message

    capture_assistant_session(result_message: message, credits_consumed: 1.0)
    record_v2_response_completed(message)
  end

  def process_v2_handoff_response
    return unless v2_handoff_tool_completed? || conversation_pending?

    v2_handoff_tool_completed? ? process_v2_handoff : process_failure_handoff
    record_v2_failure_handoff(source: Captain::ConversationEvents::Sources::TOOL) unless v2_handoff_tool_completed?

    capture_assistant_session(result_message: @handoff_message, credits_consumed: 0.0)
  end

  def v2_handoff_tool_fired? = @response['handoff_tool_called']
  def v2_handoff_tool_completed? = @v2_handoff_tool_completed == true

  def process_failure_handoff
    I18n.with_locale(@assistant.account.locale) do
      Rails.logger.info(
        "[CAPTAIN][ResponseBuilderJob] Failure handoff for account=#{account.id} conversation=#{@conversation.display_id} " \
        "reason=#{@response&.dig('action_reason')}"
      )
      create_handoff_message
      @conversation.bot_handoff!
      send_out_of_office_message_if_applicable
    end
  end

  def process_v2_handoff
    # HandoffTool already ran bot_handoff! + OOO inside the agent loop. Preserve
    # waiting_since so these messages don't clear the timestamp it left in place.
    I18n.with_locale(@assistant.account.locale) do
      create_messages(preserve_waiting_since: true) unless @response_discarded || v2_generation_errored? || @response['response'].blank?
      create_handoff_message(preserve_waiting_since: true)
    end
  end

  def send_out_of_office_message_if_applicable
    # Campaign conversations should never receive OOO templates — the campaign itself
    # serves as the initial outreach, and OOO would be confusing in that context.
    return if @conversation.campaign.present?

    ::MessageTemplates::Template::OutOfOffice.perform_if_applicable(@conversation)
  end

  def create_handoff_message(preserve_waiting_since: false)
    @handoff_message = create_outgoing_message(
      @assistant.config['handoff_message'].presence || I18n.t('conversations.captain.handoff'),
      preserve_waiting_since: preserve_waiting_since
    )
  end

  # Capture runs outside the delivery transaction and never raises (the service
  # swallows its own failures): a session-logging bug must never roll back the
  # customer reply or trigger the top-level handle_error handoff on top of it.
  def capture_assistant_session(result_message:, credits_consumed:)
    Captain::Assistant::SessionCaptureService.new(assistant: @assistant, conversation: @conversation, run_result: @run_result,
                                                  result_message: result_message, credits_consumed: credits_consumed).capture
  end

  def handle_error(error)
    log_error(error)
    @response ||= {}
    @response['action_source'] ||= 'error'
    @response['action_reason'] ||= error_action_reason(error)
    record_v2_response_failure(error_action_reason(error))
    process_error_handoff
    true
  end

  def process_error_handoff
    return unless conversation_pending?
    return if newer_customer_message_arrived?

    process_failure_handoff
    record_v2_failure_handoff(source: Captain::ConversationEvents::Sources::GENERATION_FAILURE)
  end

  def log_error(error)
    ChatwootExceptionTracker.new(error, account: account).capture_exception
  end

  def error_action_reason(error)
    error.class.name.underscore.tr('/', '_')
  end

  # A refund question the tool posted in this turn is the reply, so the model's text after it is not posted. The
  # turn is still counted and recorded like any other reply.
  def process_refund_prompt_response(message)
    return if v2_generation_errored?

    account.increment_response_usage
    capture_assistant_session(result_message: message, credits_consumed: 1.0)
    record_v2_response_completed(message)
  end

  def newer_customer_message_arrived?
    return false if @responding_to_message_id.blank?

    Conversation.uncached do
      @conversation.messages
                   .captain_response_triggering
                   .exists?(['messages.id > ?', @responding_to_message_id])
    end
  end
end
