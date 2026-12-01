class Llm::BedrockChatCompletions < RubyLLM::Protocols::ChatCompletions
  # RubyLLM sends OpenAI's developer role by default. Bedrock documents the system role for Ergo.
  def format_role(role)
    role.to_s
  end
end
