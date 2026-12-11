# A webhook shows which Messaging account our app receives through, not that the inbox token may send through it.
# Meta lists the accounts a token can send through in the whatsapp_business_messaging granular scope of debug_token.
class Whatsapp::MessagingAccountAccessService
  MESSAGING_SCOPE = 'whatsapp_business_messaging'.freeze
  # The check runs inside the webhook job, so a slow Graph API must not hold up the inbound message.
  REQUEST_TIMEOUT_SECONDS = 5
  # A denied token is asked again after this, so access granted later in Meta is picked up without a reconnect.
  DENIED_RECHECK_INTERVAL = 1.day
  # A failed inspection says nothing about access, so it is retried sooner.
  FAILED_CHECK_RECHECK_INTERVAL = 1.hour

  def initialize(channel, messaging_account_id)
    @channel = channel
    @messaging_account_id = messaging_account_id.to_s
  end

  def can_send?
    return false if Redis::Alfred.exists?(denied_key)

    granted = messaging_scope_target_ids.include?(@messaging_account_id)
    hold_back('token has no messaging access to it', DENIED_RECHECK_INTERVAL) unless granted
    granted
  rescue StandardError => e
    hold_back(e.message, FAILED_CHECK_RECHECK_INTERVAL)
    false
  end

  private

  def messaging_scope_target_ids
    token_data = graph_get('debug_token', app_access_token, input_token: api_key)['data'] || {}
    messaging_scope = Array(token_data['granular_scopes']).find { |scope| scope['scope'] == MESSAGING_SCOPE }
    Array(messaging_scope&.dig('target_ids')).map(&:to_s)
  end

  # Meta inspects a token only with its own app: the installation's for embedded signup, the customer's for manual setups.
  def app_access_token
    if @channel.provider_config['source'] == 'embedded_signup'
      return "#{GlobalConfigService.load('WHATSAPP_APP_ID', '')}|#{GlobalConfigService.load('WHATSAPP_APP_SECRET', '')}"
    end

    raise 'app secret is not set' if app_secret.blank?

    "#{graph_get('app', api_key)['id']}|#{app_secret}"
  end

  def graph_get(path, access_token, query = {})
    version = GlobalConfigService.load('WHATSAPP_API_VERSION', 'v22.0')
    response = HTTParty.get(
      "https://graph.facebook.com/#{version}/#{path}",
      headers: { 'Authorization' => "Bearer #{access_token}" }, query: query, timeout: REQUEST_TIMEOUT_SECONDS
    )
    raise "GET #{path} failed with status #{response.code}" unless response.success?

    response.parsed_response
  end

  def hold_back(reason, recheck_interval)
    Rails.logger.info("[WHATSAPP] Not naming Messaging account #{@messaging_account_id} for channel #{@channel.id}: #{reason}")
    Redis::Alfred.set(denied_key, '1', ex: recheck_interval.to_i)
  end

  # Keyed by credentials so a rotated token or a newly added app secret is checked right away.
  def denied_key
    access_digest = Digest::SHA256.hexdigest("#{@messaging_account_id}:#{api_key}:#{app_secret}")
    format(Redis::Alfred::WHATSAPP_MESSAGING_ACCOUNT_DENIED, channel_id: @channel.id, access_digest: access_digest)
  end

  def api_key
    @channel.provider_config['api_key']
  end

  def app_secret
    @channel.provider_config['app_secret']
  end
end
