# A webhook shows which Messaging account our app receives through, not that the inbox token may send through it.
# Meta lists the accounts a token can send through in the whatsapp_business_messaging granular scope of debug_token.
class Whatsapp::MessagingAccountAccessService
  MESSAGING_SCOPE = 'whatsapp_business_messaging'.freeze
  # A denied token is asked again after this, so access granted later in Meta is picked up without a reconnect.
  DENIED_RECHECK_INTERVAL = 1.day

  def initialize(channel, messaging_account_id)
    @channel = channel
    @messaging_account_id = messaging_account_id.to_s
  end

  def can_send?
    return false if Redis::Alfred.exists?(denied_key)

    granted = messaging_scope_target_ids.include?(@messaging_account_id)
    remember_denial('token has no messaging access to it') unless granted
    granted
  rescue StandardError => e
    remember_denial(e.message)
    false
  end

  private

  def messaging_scope_target_ids
    token_data = Whatsapp::FacebookApiClient.new.debug_token(@channel.provider_config['api_key'])['data'] || {}
    messaging_scope = Array(token_data['granular_scopes']).find { |scope| scope['scope'] == MESSAGING_SCOPE }
    Array(messaging_scope&.dig('target_ids')).map(&:to_s)
  end

  def remember_denial(reason)
    Rails.logger.info("[WHATSAPP] Not naming Messaging account #{@messaging_account_id} for channel #{@channel.id}: #{reason}")
    Redis::Alfred.set(denied_key, '1', ex: DENIED_RECHECK_INTERVAL.to_i)
  end

  # Keyed by token so a rotated token is checked right away instead of waiting out the previous denial.
  def denied_key
    access_digest = Digest::SHA256.hexdigest("#{@messaging_account_id}:#{@channel.provider_config['api_key']}")
    format(Redis::Alfred::WHATSAPP_MESSAGING_ACCOUNT_DENIED, channel_id: @channel.id, access_digest: access_digest)
  end
end
