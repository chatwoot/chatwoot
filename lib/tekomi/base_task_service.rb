class Tekomi::BaseTaskService
  include Integrations::LlmInstrumentation
  include Tekomi::ToolInstrumentation
  include Llm::ExceptionTrackable

  # gpt-4o-mini supports 128,000 tokens
  # 1 token is approx 4 characters
  # sticking with 120000 to be safe
  # 120000 * 4 = 480,000 characters (rounding off downwards to 400,000 to be safe)
  TOKEN_LIMIT = 400_000

  # Prepend enterprise module to subclasses when they're defined.
  # This ensures the enterprise perform wrapper is applied even when
  # subclasses define their own perform method, since prepend puts
  # the module before the class in the ancestor chain.
  def self.inherited(subclass)
    super
    subclass.prepend_mod_with('Tekomi::BaseTaskService')
  end

  pattr_initialize [:account!, { conversation_display_id: nil, user: nil }]

  private

  def event_name
    raise NotImplementedError, "#{self.class} must implement #event_name"
  end

  # Scoped the same way the conversations API scopes conversation access
  # (ConversationPolicy#show?, via Conversations::PermissionFilterService), so a
  # caller-supplied conversation_display_id can't be used to read a conversation
  # the acting user isn't a member of. Fails closed: no user, no conversation.
  def conversation
    @conversation ||= accessible_conversations.find_by(display_id: conversation_display_id)
  end

  def accessible_conversations
    return account.conversations.none if user.blank?

    Conversations::PermissionFilterService.new(account.conversations, user, account).perform
  end

  def make_api_call(messages:, feature:, schema: nil, tools: [])
    # Community edition prerequisite checks
    # Enterprise module handles these with more specific error messages (cloud vs self-hosted)
    return { error: I18n.t('tekomi.disabled'), error_code: 403 } unless tekomi_tasks_enabled?

    route = Llm::FeatureRouter.resolve(feature: feature, account: account)
    instrumentation_params = build_instrumentation_params(route[:model], messages)
    instrumentation_method = tools.any? ? :instrument_tool_session : :instrument_llm_call

    response = send(instrumentation_method, instrumentation_params) do
      execute_ruby_llm_request(route: route, messages: messages, schema: schema, tools: tools)
    end

    return response unless build_follow_up_context? && response[:message].present?

    response.merge(follow_up_context: build_follow_up_context(messages, response))
  rescue CustomExceptions::Llm::FeatureNotConfigured => e
    { error: e.message, error_code: 422 }
  end

  def execute_ruby_llm_request(route:, messages:, schema: nil, tools: [])
    chat = build_chat(route, messages: messages, schema: schema, tools: tools)

    conversation_messages = messages.reject { |m| m[:role] == 'system' }
    return { error: 'No conversation messages provided', error_code: 400, request_messages: messages } if conversation_messages.empty?

    add_messages_if_needed(chat, conversation_messages)
    build_ruby_llm_response(chat.ask(conversation_messages.last[:content]), messages)
  rescue StandardError => e
    capture_llm_exception(e)
    Llm::AlertRecorder.record(
      account: account,
      error: e,
      feature: route[:feature] || event_name,
      provider: route[:provider],
      metadata: { model: route[:model] }
    )
    { error: e.message, request_messages: messages }
  end

  def build_chat(route, messages:, schema: nil, tools: [])
    chat = route[:context].chat(model: route[:model], provider: route[:provider], assume_model_exists: true).with_params(**route[:params])
    system_msg = messages.find { |m| m[:role] == 'system' }
    chat.with_instructions(system_msg[:content]) if system_msg
    chat.with_schema(schema) if schema

    if tools.any?
      tools.each { |tool| chat = chat.with_tool(tool) }
      chat.on_end_message { |message| record_generation(chat, message, route[:model]) }
    end

    chat
  end

  def add_messages_if_needed(chat, conversation_messages)
    return if conversation_messages.length == 1

    conversation_messages[0...-1].each do |msg|
      chat.add_message(role: msg[:role].to_sym, content: msg[:content])
    end
  end

  def build_ruby_llm_response(response, messages)
    {
      message: response.content,
      usage: {
        'prompt_tokens' => response.input_tokens,
        'completion_tokens' => response.output_tokens,
        'total_tokens' => (response.input_tokens || 0) + (response.output_tokens || 0)
      },
      request_messages: messages
    }
  end

  def build_instrumentation_params(model, messages)
    {
      span_name: "llm.#{event_name}",
      account_id: account.id,
      conversation_id: conversation&.display_id,
      feature_name: event_name,
      model: model,
      messages: messages,
      temperature: nil,
      metadata: instrumentation_metadata
    }
  end

  def instrumentation_metadata
    {
      channel_type: conversation&.inbox&.channel_type
    }.compact
  end

  def conversation_messages(start_from: 0)
    messages = []
    character_count = start_from

    conversation.messages
                .where(message_type: [:incoming, :outgoing])
                .where(private: false)
                .reorder('id desc')
                .each do |message|
      content = message.content_for_llm
      next if content.blank?
      break if character_count + content.length > TOKEN_LIMIT

      messages.prepend({ role: (message.incoming? ? 'user' : 'assistant'), content: content })
      character_count += content.length
    end

    messages
  end

  def tekomi_tasks_enabled?
    account.feature_enabled?('tekomi_tasks')
  end

  # Extension point consulted by the Enterprise quota wrapper. Subclasses
  # whose calls should not consume tekomi_responses should override this to
  # return false. When false, the wrapper neither blocks the call on an
  # exhausted tekomi_responses quota nor decrements it on success — the call
  # participates in the quota system in neither direction.
  def counts_toward_usage?
    true
  end

  def exception_tracking_account
    account
  end

  def prompt_from_file(file_name)
    return Llm::Prompts.body(file_name, account: account) if Llm::Prompts.key?(file_name)

    Rails.root.join('lib/integrations/openai/openai_prompts', "#{file_name}.liquid").read
  end

  # Follow-up context for client-side refinement
  def build_follow_up_context?
    # FollowUpService should return its own updated context
    !is_a?(Tekomi::FollowUpService)
  end

  def build_follow_up_context(messages, response)
    {
      event_name: event_name,
      original_context: extract_original_context(messages),
      last_response: response[:message],
      conversation_history: [],
      channel_type: conversation&.inbox&.channel_type
    }
  end

  def extract_original_context(messages)
    # Get the most recent user message for follow-up context
    user_msg = messages.reverse.find { |m| m[:role] == 'user' }
    user_msg ? user_msg[:content] : nil
  end
end
Tekomi::BaseTaskService.prepend_mod_with('Tekomi::BaseTaskService')
