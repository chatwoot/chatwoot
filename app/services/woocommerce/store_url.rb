class WooCommerce::StoreUrl
  LOCAL_HOSTS = %w[localhost 127.0.0.1].freeze

  def self.normalize(url)
    uri = URI.parse(url.to_s.strip)
    path = uri.path.to_s.delete_suffix('/')
    "#{uri.scheme}://#{uri.host}#{port_segment(uri)}#{path}"
  rescue URI::InvalidURIError
    url.to_s
  end

  def self.valid?(url)
    uri = URI.parse(url.to_s.strip)
    return false unless uri.is_a?(URI::HTTP) && uri.host.present?
    return true if uri.scheme == 'https'

    uri.scheme == 'http' && LOCAL_HOSTS.include?(uri.host)
  rescue URI::InvalidURIError
    false
  end

  def self.port_segment(uri)
    return '' if uri.port.blank? || uri.port == uri.default_port

    ":#{uri.port}"
  end
  private_class_method :port_segment
end
