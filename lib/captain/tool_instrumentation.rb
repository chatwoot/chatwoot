module Captain::ToolInstrumentation
  extend ActiveSupport::Concern
  include Integrations::LlmInstrumentationConstants

  private

  # Custom instrumentation for tool flows - outputs just the message (not full hash)
  def instrument_tool_session(params)
    return yield unless ChatwootApp.otel_enabled?

    response = nil
    executed = false
    with_propagated_langfuse_attributes(params) do
      tracer.in_span(params[:span_name]) do |span|
        set_tool_session_attributes(span, params)
        response = yield
        executed = true
        span.set_attribute(ATTR_LANGFUSE_OBSERVATION_OUTPUT, tool_session_output(response))
        set_tool_session_error_attributes(span, response) if response.is_a?(Hash)
      end
    end
    response
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: account).capture_exception
    executed ? response : yield
  end

  # A structured answer comes back as a Hash, which a span attribute cannot hold.
  def tool_session_output(response)
    message = response[:message]
    return message if message.is_a?(String)

    message.nil? ? response.to_json : message.to_json
  end

  def set_tool_session_attributes(span, params)
    set_metadata_attributes(span, params)
    span.set_attribute(ATTR_LANGFUSE_OBSERVATION_INPUT, params[:messages].to_json)
  end

  def set_tool_session_error_attributes(span, response)
    error = response[:error] || response['error']
    return if error.blank?

    span.set_attribute(ATTR_GEN_AI_RESPONSE_ERROR, error.to_json)
    span.status = OpenTelemetry::Trace::Status.error(error.to_s.truncate(1000))
  end

  def record_generation(chat, message, model)
    return unless ChatwootApp.otel_enabled?
    return unless message.role.to_s == 'assistant'

    tracer.in_span("llm.#{event_name}.generation") do |span|
      tokens = message.tokens
      apply_current_langfuse_attributes(span)
      span.set_attribute(ATTR_GEN_AI_PROVIDER, 'openai')
      span.set_attribute(ATTR_GEN_AI_REQUEST_MODEL, model)
      set_usage_metrics(span,
                        usage: { 'prompt_tokens' => tokens.input, 'completion_tokens' => tokens.output, 'reasoning_tokens' => tokens.thinking })
      set_langfuse_attributes(span, Integrations::LlmUsageDetails.attributes(tokens))
      span.set_attribute(ATTR_LANGFUSE_OBSERVATION_INPUT, format_chat_messages(chat))
      span.set_attribute(ATTR_LANGFUSE_OBSERVATION_OUTPUT, message.content.to_s) if message.respond_to?(:content)
    end
  rescue StandardError => e
    Rails.logger.warn "Failed to record generation: #{e.message}"
  end

  def format_chat_messages(chat)
    chat.messages[0...-1].map { |m| { role: m.role.to_s, content: m.content.to_s } }.to_json
  end
end
