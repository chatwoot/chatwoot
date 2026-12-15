class Llm::ProviderCredentialValidator
  TOTAL_TIMEOUT_SECONDS = 12
  MAX_PROBE_TIMEOUT_SECONDS = 6
  PROBE_PROMPT = 'Hi'.freeze
  TRANSIENT_ERRORS = [
    RubyLLM::ServerError,
    RubyLLM::ServiceUnavailableError,
    RubyLLM::OverloadedError
  ].freeze
  NETWORK_ERRORS = [
    Faraday::Error,
    Timeout::Error,
    SocketError,
    Errno::ECONNREFUSED,
    Errno::EHOSTUNREACH,
    OpenSSL::SSL::SSLError
  ].freeze

  Result = Data.define(:errors, :warnings) do
    def valid?
      errors.empty?
    end
  end

  def self.validate_changes(submitted_settings:, saved_settings: Llm::Config.saved_settings, feature_models: {})
    new(submitted_settings: submitted_settings, saved_settings: saved_settings, feature_models: feature_models).validate
  end

  def initialize(submitted_settings:, saved_settings:, feature_models: {})
    @submitted_settings = normalize_settings(submitted_settings)
    @saved_settings = normalize_settings(saved_settings)
    @feature_models = feature_models.to_h.stringify_keys
  end

  def validate
    errors = []
    warnings = []
    deadline = Time.current + TOTAL_TIMEOUT_SECONDS

    providers_to_validate.each do |provider|
      timeout = remaining_probe_timeout(deadline)
      if timeout < 1
        warnings << warning_message('connection_failed', provider)
        next
      end

      context = Llm::Config.context_for(@submitted_settings, timeout: timeout, max_retries: 0)
      outcome = probe_provider(context, provider)
      errors << outcome[:error] if outcome[:error]
      warnings << outcome[:warning] if outcome[:warning]
    end

    Result.new(errors: errors, warnings: warnings)
  end

  private

  def normalize_settings(settings)
    raw = settings.to_h.stringify_keys
    Llm::Models.provider_setting_names.index_with { |name| raw[name].presence }
  end

  def providers_to_validate
    context = Llm::Config.context_for(@submitted_settings, timeout: MAX_PROBE_TIMEOUT_SECONDS, max_retries: 0)
    Llm::Models.providers.keys.select do |provider|
      settings_changed?(provider) && provider_configured?(context, provider)
    end
  end

  def remaining_probe_timeout(deadline)
    [(deadline - Time.current).floor, MAX_PROBE_TIMEOUT_SECONDS].min
  end

  def settings_changed?(provider)
    setting_names = Llm::Models.providers.dig(provider, 'settings') || []
    setting_names.any? { |name| @submitted_settings[name] != @saved_settings[name] }
  end

  def provider_configured?(context, provider)
    RubyLLM::Provider.providers.fetch(provider.to_sym).configured?(context.config)
  end

  def probe_provider(context, provider)
    model, explicit = probe_model_for(provider)
    chat = context.chat(**Llm::Models.chat_arguments(model))
    chat.with_max_output_tokens(1)
    chat.with_thinking(effort: :none) if disable_reasoning?(model, provider)
    chat.ask(PROBE_PROMPT)
    {}
  rescue *TRANSIENT_ERRORS => e
    log_failure(provider, e)
    { warning: warning_message('provider_unavailable', provider) }
  rescue *NETWORK_ERRORS => e
    log_failure(provider, e)
    { warning: warning_message('connection_failed', provider) }
  rescue RubyLLM::Error => e
    log_failure(provider, e)
    classify_probe_error(provider, model, explicit, e)
  end

  def classify_probe_error(provider, model, explicit, error)
    Llm::ProviderCredentialErrorClassifier.classify(
      provider: provider,
      model: model,
      explicit: explicit,
      custom_openai_endpoint: provider == 'openai' && !standard_openai_endpoint?,
      error: error
    )
  end

  def probe_model_for(provider)
    explicit_model = selected_model_for(provider)
    return [explicit_model, true] if explicit_model

    [Llm::Models.providers.dig(provider, 'probe_model'), false]
  end

  def selected_model_for(provider)
    @feature_models.each do |feature_key, model|
      next if model.blank?
      next unless Llm::Models.provider_for(model) == provider
      next unless Llm::Models.feature?(feature_key) && Llm::Models.selectable_model_for?(feature_key, model)

      return model
    end
    nil
  end

  def disable_reasoning?(model, provider)
    provider == 'openai' && standard_openai_endpoint? && Llm::Models.model_config(model)&.dig('reasoning_effort') == 'none'
  end

  def standard_openai_endpoint?
    endpoint = @submitted_settings['openai_endpoint']
    endpoint.blank? || endpoint.chomp('/') == LlmConstants::OPENAI_API_ENDPOINT
  end

  def warning_message(key, provider)
    display_name = Llm::Models.providers.dig(provider, 'display_name') || provider
    I18n.t("super_admin.captain_models.validation.warnings.#{key}", provider: display_name)
  end

  def log_failure(provider, error)
    Rails.logger.warn("[llm-provider-validator] #{provider} probe failed (#{error.class}): #{sanitized_error_message(error.message)}")
  end

  def sanitized_error_message(message)
    redacted = message.to_s.dup
    @submitted_settings.each do |name, value|
      redacted.gsub!(value, '[FILTERED]') if name.end_with?('_key') && value.present?
    end
    redacted.truncate(200)
  end
end
