require 'ssrf_filter'

module SafeMailServer
  MAX_ADDRESSES = 3

  class DisallowedAddressError < SocketError; end

  module_function

  def resolve(host)
    return [host] unless ChatwootApp.chatwoot_cloud?

    addresses = SsrfFilter::DEFAULT_RESOLVER.call(host.to_s)
    raise DisallowedAddressError, "#{host} is not a public address" unless addresses.present? && addresses.all? { |ip| public_address?(ip) }

    addresses.partition(&:ipv4?).flatten.first(MAX_ADDRESSES).map(&:to_s)
  end

  def public_address?(ip)
    return false if ip.ipv6? && SsrfFilter::NAT64_LOCAL_PREFIX.dup.include?(ip)

    blocked_ranges = ip.ipv4? ? SsrfFilter::IPV4_BLACKLIST : SsrfFilter::IPV6_BLACKLIST
    blocked_ranges.none? { |range| range.include?(ip) }
  end
end
