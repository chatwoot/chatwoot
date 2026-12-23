class Integrations::Stripe::Connection
  class ReauthorizationRequired < StandardError; end

  def initialize(hook)
    @hook = hook
  end

  def store_token!(token)
    @hook.update!(access_token: {
      access_token: token.token,
      refresh_token: token.refresh_token,
      expires_at: 1.hour.from_now.to_i
    }.to_json)
  end

  def api_token
    unless livemode? == Integrations::Stripe::Oauth.livemode?
      raise ReauthorizationRequired, 'Stripe connection environment does not match the configured key'
    end

    credentials = JSON.parse(@hook.access_token)
    return credentials.fetch('access_token') unless expiring?(credentials)

    @hook.with_lock do
      credentials = JSON.parse(@hook.access_token)
      if expiring?(credentials)
        token = OAuth2::AccessToken.new(Integrations::Stripe::Oauth.client, credentials.fetch('access_token'),
                                        refresh_token: credentials.fetch('refresh_token'))
        store_token!(token.refresh!)
        credentials = JSON.parse(@hook.access_token)
      end
      credentials.fetch('access_token')
    end
  end

  def livemode?
    # Connections created before live-mode support are sandbox connections.
    @hook.settings.fetch('livemode', false)
  end

  def usable?
    return false unless @hook.enabled? && !@hook.reauthorization_required?
    return true unless Integrations::Stripe::Oauth.configured?

    livemode? == Integrations::Stripe::Oauth.livemode?
  end

  def reauthorization_error?(error)
    error.is_a?(ReauthorizationRequired) ||
      error.is_a?(::Stripe::AuthenticationError) ||
      (error.is_a?(OAuth2::Error) && error.code == 'invalid_grant')
  end

  def prompt_reauthorization_if_needed(error)
    return false unless reauthorization_error?(error)

    @hook.prompt_reauthorization!
    true
  end

  private

  def expiring?(credentials)
    credentials.fetch('expires_at') <= 1.minute.from_now.to_i
  end
end
