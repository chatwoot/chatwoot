require 'net/http'

# Optional phone-home. Enabled only when LICENSE_HEARTBEAT_URL is set, so air-gapped partners
# simply leave it unset. Sends aggregate counts only (never conversation content) and accepts a
# renewed, signed license in the response. A failure never affects availability.
class Licensing::Installation::Heartbeat
  TIMEOUT = 5

  def self.configured?
    ENV['LICENSE_HEARTBEAT_URL'].present?
  end

  def perform
    state = InstallationState.instance
    response = post(ENV.fetch('LICENSE_HEARTBEAT_URL'), body(state))
    apply(response)
    state.update!(last_heartbeat_at: Time.current, last_heartbeat_status: "ok:#{response.code}")
  rescue StandardError => e
    InstallationState.instance.update(last_heartbeat_at: Time.current, last_heartbeat_status: "error:#{e.class}")
    Rails.logger.warn("[licensing:installation] heartbeat failed: #{e.class}: #{e.message}")
  end

  private

  def body(state)
    status = Licensing::Installation.status
    {
      installation_id: state.installation_id, license_id: state.license_id, license_state: status.state,
      version: Chatwoot.config[:version], usage: Licensing::Installation.usage, sent_at: Time.current.iso8601
    }
  end

  def post(url, payload)
    uri = URI.parse(url)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = uri.scheme == 'https'
    http.open_timeout = http.read_timeout = TIMEOUT
    request = Net::HTTP::Post.new(uri.request_uri, 'Content-Type' => 'application/json')
    request.body = payload.to_json
    http.request(request)
  end

  # Only a validly signed license is ever accepted from the server; the response itself is untrusted.
  def apply(response)
    return unless response.is_a?(Net::HTTPSuccess)

    token = JSON.parse(response.body.to_s)['license']
    return if token.blank?

    Licensing::Installation.install!(token, source: 'heartbeat')
  rescue JSON::ParserError, Licensing::Installation::Token::Invalid => e
    Rails.logger.warn("[licensing:installation] heartbeat license rejected: #{e.message}")
  end
end
