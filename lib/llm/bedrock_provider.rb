# Serves Amazon models over Bedrock's OpenAI-compatible endpoint, which accepts a Bedrock API key.
# RubyLLM's own Bedrock provider needs IAM keys and uses Converse, which rejects the OpenAI-style options Captain sends.
class Llm::BedrockProvider < RubyLLM::Provider
  protocol :chat_completions, Llm::BedrockChatCompletions

  def self.configuration_options
    %i[bedrock_openai_api_key bedrock_openai_region]
  end

  def self.configuration_requirements
    configuration_options
  end

  def api_base
    "https://bedrock-runtime.#{@config.bedrock_openai_region}.amazonaws.com/openai/v1"
  end

  def headers
    { 'Authorization' => "Bearer #{@config.bedrock_openai_api_key}" }
  end
end
