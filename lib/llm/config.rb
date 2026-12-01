require 'ruby_llm'

module Llm::Config
  DEFAULT_MODEL = 'gpt-6-luna'.freeze

  class << self
    def initialized?
      @initialized ||= false
    end

    def initialize!
      return if @initialized

      configure_ruby_llm
      @initialized = true
    end

    def reset!
      @initialized = false
    end

    def with_api_key(api_key, api_base: nil)
      initialize!
      context = RubyLLM.context do |config|
        config.openai_api_key = api_key
        config.openai_api_base = api_base
      end

      yield context
    end

    private

    def configure_ruby_llm
      RubyLLM::Provider.register(:bedrock_openai, Llm::BedrockProvider)
      RubyLLM.configure do |config|
        config.bedrock_openai_api_key = bedrock_config('CAPTAIN_BEDROCK_API_KEY')
        config.bedrock_openai_region = bedrock_config('CAPTAIN_BEDROCK_REGION')
        config.openai_api_key = system_api_key if system_api_key.present?
        config.openai_api_base = "#{openai_endpoint.chomp('/')}/v1" if openai_endpoint.present?
        config.model_registry_file = Rails.root.join('config/llm_models.json').to_s
        config.openai_protocol = :chat_completions
        config.logger = Rails.logger
      end
    end

    def system_api_key
      InstallationConfig.find_by(name: 'CAPTAIN_OPEN_AI_API_KEY')&.value
    end

    def bedrock_config(name)
      InstallationConfig.find_by(name: name)&.value.presence
    end

    def openai_endpoint
      InstallationConfig.find_by(name: 'CAPTAIN_OPEN_AI_ENDPOINT')&.value
    end
  end
end
