require 'ruby_llm'

module Llm::Config
  DEFAULT_MODEL = 'gpt-6-luna'.freeze
  # The provider settings with an installation config of their own. The rest are saved in CAPTAIN_LLM_PROVIDER_SETTINGS.
  OWN_CONFIGS = {
    'openai_api_key' => 'CAPTAIN_OPEN_AI_API_KEY',
    'openai_endpoint' => 'CAPTAIN_OPEN_AI_ENDPOINT',
    'openrouter_api_key' => 'CAPTAIN_OPENROUTER_API_KEY'
  }.freeze

  class << self
    # Gives RubyLLM the saved provider settings. Callers run this before a request, and it applies the settings again
    # once a Super Admin saves different ones, so a change needs no restart.
    def initialize!
      settings = saved_settings
      return if settings == @applied_settings

      RubyLLM.configure { |config| apply(config, settings) }
      @applied_settings = settings
    end

    # Every setting config/llm.yml lists for a provider, nil when it is not saved. Read through the GlobalConfig cache,
    # which a saved installation config clears, because every Captain request reads them.
    def saved_settings
      shared = GlobalConfig.get_value('CAPTAIN_LLM_PROVIDER_SETTINGS').to_h
      Llm::Models.provider_setting_names.index_with do |name|
        (OWN_CONFIGS.key?(name) ? GlobalConfig.get_value(OWN_CONFIGS[name]) : shared[name]).presence
      end
    end

    def provider_ready?(provider)
      initialize!
      RubyLLM::Provider.providers.fetch(provider.to_sym).configured?(RubyLLM.config)
    end

    def saved_providers
      Llm::Models.providers.keys.select { |provider| provider_ready?(provider) }
    end

    def context_for(settings, timeout: nil, max_retries: nil)
      RubyLLM.context do |config|
        apply(config, settings)
        config.request_timeout = timeout if timeout
        config.max_retries = max_retries unless max_retries.nil?
      end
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

    def apply(config, settings)
      endpoint = settings['openai_endpoint']
      settings.except('openai_endpoint').each { |name, value| config.public_send("#{name}=", value) }
      config.openai_api_base = endpoint && "#{endpoint.chomp('/')}/v1"
      config.model_registry_file = Rails.root.join('config/llm_models.json').to_s
      config.openai_protocol = :chat_completions
      config.logger = Rails.logger
    end
  end
end
