class Llm::ProviderCredentialErrorClassifier
  BILLING_ERROR_PATTERN = /credit|balance|billing|quota|insufficient_quota|payment|plan/i
  RATE_LIMIT_BILLING_PATTERN = /insufficient_quota|exceeded your current quota|out of credits|credit balance/i
  AUTH_ERROR_PATTERN = /api[_\s-]?key|unauthorized|authentication|invalid[_\s-]?signature|unrecognizedclient|invalidclienttokenid|expiredtoken/i
  BEDROCK_ACCESS_PATTERN = /accessdenied|access denied|not authorized to perform/i

  def self.classify(provider:, model:, explicit:, custom_openai_endpoint:, error:)
    new(
      provider: provider,
      model: model,
      explicit: explicit,
      custom_openai_endpoint: custom_openai_endpoint,
      error: error
    ).classify
  end

  def initialize(provider:, model:, explicit:, custom_openai_endpoint:, error:)
    @provider = provider
    @model = model
    @explicit = explicit
    @custom_openai_endpoint = custom_openai_endpoint
    @error = error
  end

  def classify
    case @error
    when RubyLLM::UnauthorizedError
      { error: error_message('invalid_credentials') }
    when RubyLLM::PaymentRequiredError
      { error: error_message('insufficient_credits') }
    when RubyLLM::ForbiddenError
      classify_forbidden
    when RubyLLM::BadRequestError
      classify_bad_request
    when RubyLLM::RateLimitError
      classify_rate_limit
    else
      classify_other
    end
  end

  private

  def classify_forbidden
    message = @error.message.to_s
    return { error: error_message('insufficient_credits') } if message.match?(BILLING_ERROR_PATTERN)
    return { warning: warning_message('model_access_unverified') } if bedrock_fallback_access_denied?(message)

    { error: error_message('invalid_credentials') }
  end

  def classify_bad_request
    message = @error.message.to_s
    return { error: error_message('insufficient_credits') } if message.match?(BILLING_ERROR_PATTERN)
    return { error: error_message('invalid_credentials') } if message.match?(AUTH_ERROR_PATTERN)
    return { warning: warning_message('model_access_unverified') } if @provider == 'bedrock' && !@explicit
    return { warning: warning_message('probe_unsupported') } if !@explicit && @custom_openai_endpoint

    { error: error_message('request_rejected', status: error_status(default: 400)) }
  end

  def classify_rate_limit
    return { error: error_message('insufficient_credits') } if @error.message.to_s.match?(RATE_LIMIT_BILLING_PATTERN)

    { warning: warning_message('rate_limited') }
  end

  def classify_other
    status = error_status(default: nil)
    return classify_not_found if status == 404

    { error: error_message('request_rejected', status: status || 400) }
  end

  def classify_not_found
    return { warning: warning_message('model_access_unverified') } if !@explicit && (@provider == 'bedrock' || @custom_openai_endpoint)

    { error: error_message('model_unavailable', model: Llm::Models.display_name_for(@model)) }
  end

  def bedrock_fallback_access_denied?(message)
    @provider == 'bedrock' && !@explicit && message.match?(BEDROCK_ACCESS_PATTERN)
  end

  def error_status(default: 400)
    @error.respond_to?(:response) ? (@error.response&.status || default) : default
  end

  def error_message(key, **)
    I18n.t("super_admin.captain_models.validation.errors.#{key}", provider: provider_display_name, **)
  end

  def warning_message(key)
    I18n.t("super_admin.captain_models.validation.warnings.#{key}", provider: provider_display_name)
  end

  def provider_display_name
    Llm::Models.providers.dig(@provider, 'display_name') || @provider
  end
end
