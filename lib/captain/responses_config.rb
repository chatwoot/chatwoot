module Captain::ResponsesConfig
  # account is required so that no caller leaves out the account's reasoning effort. Pass nil when there is no account.
  def self.options(model:, temperature:, account:, feature: 'assistant')
    options = { temperature: Llm::Models.temperature_for(model, temperature) }
    options[:protocol] = :responses if Llm::Models.provider_for(model) == 'openai' && Llm::FeatureRouter.standard_openai_endpoint?
    effort = Llm::FeatureRouter.reasoning_effort(feature: feature, model: model, account: account)
    options[:thinking] = { effort: effort } if effort
    # A model config/llm.yml runs at effort none accepts a temperature only at none, which a custom endpoint is not sent.
    needs_reasoning_off = Llm::Models.model_config(model)&.dig('reasoning_effort') == 'none'
    options[:temperature] = nil if effort ? effort != :none : needs_reasoning_off
    options
  end

  def self.request_metadata(model:, account:, feature: nil)
    provider = Llm::Models.provider_for(model)
    return {} if provider.nil?

    request_options = options(model: model, temperature: nil, feature: feature, account: account)
    api_protocol = (request_options[:protocol] || :chat_completions).to_s if provider == 'openai'
    { api_protocol: api_protocol, reasoning_effort: request_options.dig(:thinking, :effort) }.compact
  end

  # OpenAI, and a custom model on the OpenAI endpoint, take JSON mode as a request option. Every other provider gets
  # a schema through RubyLLM, which maps it to that provider's own structured output API.
  def self.openai_json_mode?(model)
    Llm::Models.provider_for(model).in?([nil, 'openai'])
  end

  def self.json_format_options(protocol:, format: { type: 'json_object' })
    return { text: { format: format } } if protocol == :responses

    { response_format: format }
  end

  def self.metadata(chat, protocol: nil)
    api_protocol = protocol || chat.provider.config.openai_protocol if chat.provider.slug == 'openai'
    { api_protocol: api_protocol, reasoning_effort: chat.thinking&.dig(:effort) }.compact
  end
end
