class Llm::ProviderCredentialValidator
  TIMEOUT_SECONDS = 10
  PROBE_PROMPT = 'Hi'.freeze
  BILLING_ERROR_PATTERN = /credit|balance|billing|quota|insufficient_quota|payment|plan/i
  AUTH_ERROR_PATTERN = /api[_\s-]?key|unauthorized|authentication|invalid[_\s-]?signature|unrecognizedclient|invalidclienttokenid|expiredtoken/i
  BEDROCK_ACCESS_PATTERN = /accessdenied|access denied|not authorized to perform/i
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
    context = Llm::Config.context_for(@submitted_settings, timeout: TIMEOUT_SECONDS, max_retries: 0)

    providers_to_validate(context).each do |provider|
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

  def providers_to_validate(context)
    Llm::Models.providers.keys.select do |provider|
      settings_changed?(provider) && provider_configured?(context, provider)
    end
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
    classify_ruby_llm_error(provider, model, explicit, e)
  end

  def probe_model_for(provider)
    explicit_model = selected_model_for(provider)
    return [explicit_model, true] if explicit_model

    [Llm::Models.providers.dig(provider, 'probe_model'), false]
  end

  def selected_model_for(provider)
    [@feature_models, GlobalConfig.get_value('CAPTAIN_FEATURE_MODELS').to_h].each do |models|
      models.each do |feature_key, model|
        next if model.blank?
        next unless Llm::Models.provider_for(model) == provider
        next unless Llm::Models.feature?(feature_key) && Llm::Models.selectable_model_for?(feature_key, model)

        return model
      end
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

  def classify_ruby_llm_error(provider, model, explicit, error)
    case error
    when RubyLLM::UnauthorizedError
      { error: error_message('invalid_credentials', provider) }
    when RubyLLM::PaymentRequiredError
      { error: error_message('insufficient_credits', provider) }
    when RubyLLM::ForbiddenError
      classify_forbidden_error(provider, explicit, error)
    when RubyLLM::BadRequestError
      classify_bad_request_error(provider, explicit, error)
    when RubyLLM::RateLimitError
      classify_rate_limit_error(provider, error)
    else
      classify_other_error(provider, model, explicit, error)
    end
  end

  def classify_forbidden_error(provider, explicit, error)
    message = error.message.to_s
    return { error: error_message('insufficient_credits', provider) } if message.match?(BILLING_ERROR_PATTERN)
    return { warning: warning_message('model_access_unverified', provider) } if bedrock_fallback_access_denied?(provider, explicit, message)

    { error: error_message('invalid_credentials', provider) }
  end

  def classify_bad_request_error(provider, explicit, error)
    message = error.message.to_s
    return { error: error_message('insufficient_credits', provider) } if message.match?(BILLING_ERROR_PATTERN)
    return { error: error_message('invalid_credentials', provider) } if message.match?(AUTH_ERROR_PATTERN)
    return { warning: warning_message('probe_unsupported', provider) } if custom_openai_fallback?(provider, explicit)

    { error: error_message('request_rejected', provider, status: error_status(error, default: 400)) }
  end

  def classify_rate_limit_error(provider, error)
    return { error: error_message('insufficient_credits', provider) } if error.message.to_s.match?(BILLING_ERROR_PATTERN)

    { warning: warning_message('rate_limited', provider) }
  end

  def classify_other_error(provider, model, explicit, error)
    status = error_status(error, default: nil)
    return classify_not_found_error(provider, model, explicit) if status == 404

    { error: error_message('request_rejected', provider, status: status || 400) }
  end

  def classify_not_found_error(provider, model, explicit)
    if !explicit && (provider == 'bedrock' || custom_openai_endpoint?(provider))
      return { warning: warning_message('model_access_unverified', provider) }
    end

    { error: error_message('model_unavailable', provider, model: Llm::Models.display_name_for(model)) }
  end

  def bedrock_fallback_access_denied?(provider, explicit, message)
    provider == 'bedrock' && !explicit && message.match?(BEDROCK_ACCESS_PATTERN)
  end

  def custom_openai_fallback?(provider, explicit)
    !explicit && custom_openai_endpoint?(provider)
  end

  def custom_openai_endpoint?(provider)
    provider == 'openai' && !standard_openai_endpoint?
  end

  def error_status(error, default: 400)
    error.respond_to?(:response) ? (error.response&.status || default) : default
  end

  def error_message(key, provider, **)
    I18n.t("super_admin.captain_models.validation.errors.#{key}", provider: provider_display_name(provider), **)
  end

  def warning_message(key, provider)
    I18n.t("super_admin.captain_models.validation.warnings.#{key}", provider: provider_display_name(provider))
  end

  def provider_display_name(provider)
    Llm::Models.providers.dig(provider, 'display_name') || provider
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
