module Captain::Assistant::TracePayloadHelper
  include Integrations::LlmInstrumentationConstants

  private

  def enrich_context_with_trace_payload!(context, message_history, message_to_process)
    context[:captain_v2_trace_input] = serialize_trace_messages(message_history)
    context[:captain_v2_trace_current_input] = serialize_trace_content(message_to_process)
    context[:captain_v2_trace_history_messages] = serialize_history_manifest(message_history)
  end

  def record_root_span_payload(context)
    root_span = context.dig(:__otel_tracing, :root_span)
    return unless root_span&.context&.valid?

    context[:captain_v2_trace_id] = root_span.context.hex_trace_id
    history_messages = context[:captain_v2_trace_history_messages]
    root_span.set_attribute(format(ATTR_LANGFUSE_METADATA, 'history_messages'), history_messages) if history_messages
  end

  def serialize_history_manifest(message_history)
    return if message_history.none? { |message| message[:id] }

    message_history.map do |message|
      { id: message[:id], sender_type: message[:sender_type], created_at: message[:created_at] }
    end.to_json
  end

  def serialize_trace_messages(message_history)
    message_history.map do |message|
      {
        role: message[:role].to_s,
        content: trace_content_payload(message[:content])
      }
    end.to_json
  end

  def serialize_trace_content(content)
    payload = trace_content_payload(content)
    return '' if payload.blank?

    payload.is_a?(String) ? payload : payload.to_json
  end

  def trace_content_payload(content)
    case content
    when Array, Hash
      content
    when NilClass
      ''
    else
      content.to_s
    end
  end
end
