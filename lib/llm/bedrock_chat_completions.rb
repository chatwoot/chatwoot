class Llm::BedrockChatCompletions < RubyLLM::Protocols::ChatCompletions
  # Ergo always reasons, and the reasoning counts toward the output limit. AWS asks for at least 8,192 tokens, because a
  # lower limit can leave the answer empty.
  MIN_OUTPUT_TOKENS = 8192

  def render_payload(messages, **)
    payload = super
    payload[:max_completion_tokens] = payload.delete(:max_tokens) || MIN_OUTPUT_TOKENS
    payload
  end

  # RubyLLM sends OpenAI's developer role by default. Bedrock documents the system role for Ergo.
  def format_role(role)
    role.to_s
  end
end
