## Validates the CRM URL an account admin saves for its Perfex connection. The server calls
## this URL with the account's API key, so it must be http(s) and must not resolve to a
## loopback, private or link-local address (set SAFE_FETCH_ALLOW_PRIVATE_NETWORK to allow that).
class Crm::Perfex::UrlValidator
  BLOCKED_RANGES = %w[
    0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12
    192.0.0.0/24 192.168.0.0/16 198.18.0.0/15 224.0.0.0/4 240.0.0.0/4
    ::/128 ::1/128 fc00::/7 fe80::/10 ff00::/8
  ].map { |range| IPAddr.new(range) }.freeze

  # Returns nil when the URL is acceptable, otherwise an error symbol.
  def self.error_for(url)
    host = http_host(url)
    return :invalid if host.blank?
    return if SafeFetch.allow_private_network?

    addresses = Resolv.getaddresses(host)
    return :unresolvable if addresses.empty?

    :private_network if addresses.any? { |address| blocked?(address) }
  end

  def self.http_host(url)
    uri = URI.parse(url.to_s.strip)
    uri.host if uri.is_a?(URI::HTTP)
  rescue URI::InvalidURIError
    nil
  end

  def self.blocked?(address)
    ip = IPAddr.new(address)
    ip = ip.native if ip.ipv6?
    BLOCKED_RANGES.any? { |range| range.include?(ip) }
  rescue IPAddr::InvalidAddressError
    true
  end
  private_class_method :http_host, :blocked?
end
