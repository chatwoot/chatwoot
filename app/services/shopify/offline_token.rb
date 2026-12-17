class Shopify::OfflineToken
  class Error < StandardError; end
  class ReauthorizationRequired < Error; end
  class UpdateInProgress < Error; end

  REFRESH_WINDOW = 1.minute
  LOCK_TTL = 1.minute
  REQUEST_TIMEOUT = 5
  METADATA_KEYS = %w[refresh_token access_token_expires_at refresh_token_expires_at].freeze

  def self.exchange_code(oauth_client:, code:, redirect_uri:)
    credentials(oauth_client.auth_code.get_token(code, redirect_uri: redirect_uri, expiring: 1))
  rescue OAuth2::Error, Faraday::Error
    raise Error, 'Shopify could not issue an expiring offline access token', cause: nil
  end

  def self.credentials(response)
    payload = response.response.parsed.to_h.stringify_keys
    now = Time.current.to_i
    access_ttl = Integer(payload.fetch('expires_in'))
    refresh_ttl = Integer(payload.fetch('refresh_token_expires_in'))
    access_token = payload.fetch('access_token')
    refresh_token = payload.fetch('refresh_token')
    if access_token.blank? || refresh_token.blank? || !access_ttl.positive? || !refresh_ttl.positive?
      raise Error, 'Shopify did not return valid expiring offline credentials'
    end

    {
      'access_token' => access_token,
      'refresh_token' => refresh_token,
      'scope' => payload.fetch('scope'),
      'access_token_expires_at' => now + access_ttl,
      'refresh_token_expires_at' => now + refresh_ttl
    }
  rescue ArgumentError, KeyError, TypeError
    raise Error, 'Shopify did not return valid expiring offline credentials'
  end

  def self.hook_attributes(credentials, settings:)
    {
      access_token: credentials.fetch('access_token'),
      shopify_refresh_token: credentials['refresh_token'],
      settings: settings.merge(credentials.slice('access_token_expires_at', 'refresh_token_expires_at'))
    }
  end

  def self.installation_attributes(credentials, shop:, connected_at:)
    settings = { scope: credentials['scope'], connected_at: connected_at, installation_id: SecureRandom.uuid }
    hook_attributes(credentials, settings: settings).merge(app_id: 'shopify', status: 'enabled', reference_id: shop)
  end

  def self.with_lock(shop)
    key = "shopify_offline_token:#{Shopify::ShopDomain.normalize(shop)}"
    owner = SecureRandom.uuid
    locked = Redis::Alfred.set(key, owner, nx: true, ex: LOCK_TTL.to_i)
    raise UpdateInProgress, 'Shopify credentials are being updated. Try again shortly.' unless locked

    yield
  ensure
    Redis::Alfred.delete_if_equals(key, owner) if locked
  end

  def initialize(hook:)
    @hook = hook
  end

  def access_token
    return @hook.access_token unless refresh_due?

    renew_if_needed
  rescue ActiveRecord::RecordNotFound
    raise ReauthorizationRequired, 'Reconnect your Shopify store to continue'
  end

  private

  def renew_if_needed
    self.class.with_lock(@hook.reference_id) do
      @hook.reload
      ensure_connected!
      refresh! if refresh_due?
      @hook.access_token
    end
  rescue UpdateInProgress
    @hook.reload
    ensure_connected!
    raise if @hook.settings.fetch('access_token_expires_at') <= Time.current.to_i

    @hook.access_token
  end

  def refresh_due?
    expires_at = @hook.settings['access_token_expires_at']
    expires_at.present? && expires_at <= REFRESH_WINDOW.from_now.to_i
  end

  def ensure_connected!
    return if @hook.enabled? && @hook.access_token.present? && @hook.settings['custom_app_id'].blank?

    raise ReauthorizationRequired, 'Reconnect your Shopify store to continue'
  end

  def refresh!
    refresh_token = @hook.shopify_refresh_token
    if refresh_token.blank? || @hook.settings.fetch('refresh_token_expires_at') <= Time.current.to_i
      raise ReauthorizationRequired, 'Reconnect your Shopify store to continue'
    end

    installation_id = @hook.settings.fetch('installation_id')
    credentials = exchange_refresh_token(refresh_token)
    @hook.with_lock do
      ensure_connected!
      if @hook.settings['installation_id'] != installation_id || @hook.shopify_refresh_token != refresh_token
        raise Error, 'Shopify credentials changed while renewing the access token'
      end

      settings = @hook.settings.merge('scope' => credentials.fetch('scope'))
      @hook.update!(self.class.hook_attributes(credentials, settings: settings))
    end
  end

  def exchange_refresh_token(refresh_token)
    response = oauth_client.get_token('grant_type' => 'refresh_token', 'refresh_token' => refresh_token)
    self.class.credentials(response)
  rescue OAuth2::Error => e
    revoked = e.code == 'invalid_grant' || e.response&.status == 401
    raise ReauthorizationRequired, 'Reconnect your Shopify store to continue', cause: nil if revoked

    raise Error, 'Shopify could not renew its access token', cause: nil
  rescue Faraday::Error
    raise Error, 'Shopify could not renew its access token', cause: nil
  end

  def oauth_client
    shop = Shopify::ShopDomain.normalize(@hook.reference_id)
    raise Error, 'Invalid Shopify shop domain' unless Shopify::ShopDomain.valid?(shop)

    OAuth2::Client.new(GlobalConfigService.load('SHOPIFY_CLIENT_ID', nil), GlobalConfigService.load('SHOPIFY_CLIENT_SECRET', nil),
                       site: "https://#{shop}", token_url: '/admin/oauth/access_token', auth_scheme: :request_body,
                       connection_opts: { request: { open_timeout: REQUEST_TIMEOUT, timeout: REQUEST_TIMEOUT } })
  end
end
