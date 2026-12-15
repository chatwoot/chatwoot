module Llm::Models
  CONFIG = YAML.load_file(Rails.root.join('config/llm.yml')).freeze

  class << self
    def providers = CONFIG.fetch('providers')
    def models = CONFIG.fetch('models')
    def features = CONFIG.fetch('features')
    def feature_keys = features.reject { |_key, config| config['internal'] }.keys
    def internal_feature_keys = features.select { |_key, config| config['internal'] }.keys
    def model_feature_keys = features.keys

    def internal_feature?(feature)
      features.dig(feature.to_s, 'internal') == true
    end

    def feature?(feature)
      features.key?(feature.to_s)
    end

    def default_model_for(feature)
      features.dig(feature.to_s, 'default')
    end

    def models_for(feature)
      features.dig(feature.to_s, 'models') || []
    end

    def valid_model_for?(feature, model_name)
      models_for(feature).include?(model_name.to_s)
    end

    def model_config(model_name)
      models[model_name.to_s]
    end

    # A model is named by its config/llm.yml ID, or by "provider:model_id" for another model in the RubyLLM registry.
    # Any other name, such as a custom model on a self-hosted endpoint, has no known provider and is sent as given.
    def provider_for(model_name)
      model_config(model_name)&.dig('provider') || Llm::Registry.find(model_name)&.provider
    end

    def chat_arguments(model_name)
      { model: Llm::Registry.find(model_name)&.id || model_name, provider: provider_for(model_name) }
    end

    # The RubyLLM settings, such as anthropic_api_key, that a Super Admin can save for the providers in config/llm.yml.
    def provider_setting_names
      providers.values.flat_map { |provider| provider.fetch('settings') }
    end

    def display_name_for(model_name)
      model_config(model_name)&.dig('display_name') || Llm::Registry.find(model_name)&.name || model_name
    end

    def configurable_features_by_surface
      configurable = features.reject { |_key, config| config['openai_only'] }
      by_surface = configurable.keys.group_by { |key| internal_feature?(key) ? 'internal' : configurable[key].fetch('surface') }
      by_surface.slice(*CONFIG.fetch('surfaces'))
    end

    def response_schema(model_name, schema)
      anthropic_schema?(model_name) ? Llm::AnthropicSchema.from(schema) : schema
    end

    def anthropic_schema?(model_name)
      provider = provider_for(model_name)
      return true if provider == 'anthropic'

      provider == 'bedrock' && Llm::Registry.find(model_name)&.family.to_s.start_with?('claude')
    end

    def registry_entry(model_name)
      arguments = chat_arguments(model_name)
      RubyLLM.models.find(arguments[:model], provider: arguments[:provider])
    end

    def selectable_model_for?(feature, model_name)
      return true if valid_model_for?(feature, model_name)
      return false if features.dig(feature.to_s, 'openai_only')

      model = Llm::Registry.find(model_name)
      model.present? && Llm::Registry.usable?(model)
    end

    # config/llm.yml can override the registry, which `rake ruby_llm:refresh_models` regenerates.
    def temperature_for(model_name, temperature)
      supported = model_config(model_name)&.dig('temperature')
      supported = registry_entry(model_name).metadata[:temperature] if supported.nil?
      temperature unless supported == false
    end

    def feature_config(feature_key)
      feature = features[feature_key.to_s]
      return nil unless feature

      {
        models: models_for(feature_key).map do |model_name|
          model = model_config(model_name)
          {
            id: model_name,
            display_name: model['display_name'],
            provider: model['provider'],
            coming_soon: model['coming_soon'],
            credit_multiplier: model['credit_multiplier']
          }
        end,
        default: feature['default']
      }
    end
  end
end
