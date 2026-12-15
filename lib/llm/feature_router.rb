module Llm::FeatureRouter
  class UnknownFeatureError < StandardError; end

  CAPTAIN_V2_ASSISTANT_MODEL = 'gpt-5.2'.freeze
  # The levels a Super Admin can set for a feature, for the installation or for one account. "none" turns reasoning off.
  REASONING_EFFORTS = %w[none low medium high].freeze

  class << self
    # Every Captain feature resolves its model here. The first match wins:
    #   1. the account's override for the feature
    #   2. the installation's default for the feature, set in Super Admin
    #   3. the Captain assistant model, for an account with Captain
    #   4. the feature default in config/llm.yml
    def resolve(feature:, account: nil)
      feature_key = known_feature_key(feature)
      account_model = selectable(feature_key, account&.captain_models&.[](feature_key))
      return route(feature_key, account_model, :account_override) if account_model

      account_default(feature: feature_key, account: account)
    end

    # The route an account gets while it has no override of its own.
    def account_default(feature:, account: nil)
      feature_key = known_feature_key(feature)
      installation_default = selectable(feature_key, installation_config('CAPTAIN_FEATURE_MODELS')[feature_key])
      return route(feature_key, installation_default, :installation_default) if installation_default

      route(feature_key, captain_assistant_model(account, feature_key) || Llm::Models.default_model_for(feature_key), :default)
    end

    # The feature's reasoning effort, when the registry lists it as a value the model accepts. A model that does not
    # list it runs at its provider's default.
    def reasoning_effort(feature:, model:, account: nil)
      supported_reasoning_effort(model, configured_reasoning_effort(feature, model, account))
    end

    def default_reasoning_effort(feature:, model:)
      provider = Llm::Models.provider_for(model)
      return unless reasoning_settings_apply?(provider)

      supported_reasoning_effort(model, built_in_reasoning_effort(feature, model, provider))
    end

    def standard_openai_endpoint?
      endpoint = InstallationConfig.find_by(name: 'CAPTAIN_OPEN_AI_ENDPOINT')&.value
      endpoint.blank? || endpoint.chomp('/') == LlmConstants::OPENAI_API_ENDPOINT
    end

    private

    # The account's effort for the feature, or else the installation's, or else the one config/llm.yml sets. Custom
    # model names and custom OpenAI endpoints get none.
    def configured_reasoning_effort(feature, model, account)
      provider = Llm::Models.provider_for(model)
      return unless reasoning_settings_apply?(provider)

      account&.captain_reasoning_efforts&.[](feature.to_s).presence ||
        installation_config('CAPTAIN_FEATURE_REASONING_EFFORTS')[feature.to_s].presence ||
        built_in_reasoning_effort(feature, model, provider)
    end

    def supported_reasoning_effort(model, effort)
      effort.to_sym if effort && Llm::Models.registry_entry(model).reasoning_option_values(:effort).include?(effort)
    end

    def reasoning_settings_apply?(provider)
      provider == 'openai' ? standard_openai_endpoint? : provider.present?
    end

    # Read through the GlobalConfig cache because every Captain request resolves a model and an effort.
    def installation_config(name)
      GlobalConfig.get_value(name).to_h
    end

    # config/llm.yml sets an effort for the feature, or else for the model. Its "none" was tuned for OpenAI models and
    # goes only to them: sent "none", Claude Haiku 5.5 on OpenRouter stopped calling its tools.
    def built_in_reasoning_effort(feature, model, provider)
      effort = Llm::Models.features.dig(feature.to_s, 'reasoning_effort') || Llm::Models.model_config(model)&.dig('reasoning_effort')
      effort unless effort == 'none' && provider != 'openai'
    end

    def known_feature_key(feature)
      feature_key = feature.to_s
      raise UnknownFeatureError, "Unknown LLM feature: #{feature_key}" unless Llm::Models.feature?(feature_key)

      feature_key
    end

    def route(feature_key, model, source)
      { feature: feature_key, provider: Llm::Models.provider_for(model), model: model, source: source }
    end

    # A saved model the feature can no longer use is ignored.
    def selectable(feature_key, model)
      model if model.present? && Llm::Models.selectable_model_for?(feature_key, model)
    end

    def captain_assistant_model(account, feature_key)
      return unless feature_key == 'assistant'
      return unless account&.feature_enabled?('captain_integration')

      CAPTAIN_V2_ASSISTANT_MODEL
    end
  end
end
