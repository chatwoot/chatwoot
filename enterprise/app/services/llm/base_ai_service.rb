# frozen_string_literal: true

# Base service for LLM operations using RubyLLM.
# New features should inherit from this class.
class Llm::BaseAiService
  DEFAULT_MODEL = Llm::Config::DEFAULT_MODEL
  DEFAULT_TEMPERATURE = 1.0

  attr_reader :model, :temperature

  def initialize(feature: nil, account: nil)
    @llm_feature = feature
    @llm_account = account

    Llm::Config.initialize!
    setup_model
    setup_temperature
  end

  def chat(model: @model, temperature: @temperature, thinking: nil, feature: @llm_feature, **)
    options = Captain::ResponsesConfig.options(model: model, temperature: temperature, feature: feature, account: @llm_account)
    thinking ||= options[:thinking]
    llm_chat = RubyLLM.chat(**Llm::Models.chat_arguments(model), **options.slice(:protocol), **)
    llm_chat.with_thinking(**thinking) if thinking
    return llm_chat if options[:temperature].nil? || (thinking && thinking[:effort] != :none)

    llm_chat.with_temperature(options[:temperature])
  end

  def json_chat(schema:, model: @model, feature: @llm_feature, temperature: @temperature)
    llm_chat = chat(model: model, feature: feature, temperature: temperature)
    return llm_chat.with_schema(Llm::Models.response_schema(model, schema)) unless Captain::ResponsesConfig.openai_json_mode?(model)

    options = Captain::ResponsesConfig.options(model: model, temperature: temperature, feature: feature, account: @llm_account)
    format = { type: 'json_object' }
    # Responses JSON mode requires a JSON instruction in input, even when instructions already specify the output format.
    llm_chat.add_message(role: :user, content: 'Respond with valid JSON.') if options[:protocol] == :responses
    llm_chat.with_provider_options(Captain::ResponsesConfig.json_format_options(protocol: options[:protocol], format: format))
  end

  private

  def llm_instrumentation_params(params)
    feature = params[:llm_feature] || @llm_feature
    options = Captain::ResponsesConfig.options(model: params[:model], temperature: params[:temperature], feature: feature, account: @llm_account)
    metadata = Captain::ResponsesConfig.request_metadata(model: params[:model], feature: feature, account: @llm_account)
    params.merge(temperature: options[:temperature], metadata: params[:metadata].to_h.merge(metadata))
  end

  # Strips markdown code fences (```json ... ``` or ``` ... ```) that some
  # LLM providers/gateways wrap around JSON responses despite response_format hints.
  def sanitize_json_response(response)
    return response if response.nil?

    response.strip.sub(/\A```(?:\w*)\s*\n?/, '').sub(/\n?\s*```\s*\z/, '').strip
  end

  def setup_model
    @model = @llm_feature.present? ? Llm::FeatureRouter.resolve(feature: @llm_feature, account: @llm_account)[:model] : DEFAULT_MODEL
  end

  def setup_temperature
    @temperature = DEFAULT_TEMPERATURE
  end
end
