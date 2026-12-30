class WooCommerce::Client
  class Error < StandardError; end

  OPEN_TIMEOUT = 2
  READ_TIMEOUT = 10
  MAX_BYTES = 1.megabyte

  def initialize(hook:)
    @hook = hook
  end

  def verify_credentials!
    get('/wp-json/wc/v3/orders', per_page: 1)
    true
  end

  def get(path, query = {})
    url = "#{store_url}#{path}"
    url = "#{url}?#{query.to_query}" if query.present?
    payload = nil

    SafeFetch.fetch(
      url,
      http_basic_authentication: [consumer_key, consumer_secret],
      allowed_content_type_prefixes: [],
      allowed_content_types: ['application/json'],
      open_timeout: OPEN_TIMEOUT,
      read_timeout: READ_TIMEOUT,
      max_bytes: MAX_BYTES
    ) do |result|
      payload = JSON.parse(result.tempfile.read)
    end

    payload
  rescue SafeFetch::Error, JSON::ParserError => e
    raise Error, e.message
  end

  private

  attr_reader :hook

  def store_url
    hook.settings['store_url']
  end

  def consumer_key
    hook.settings['consumer_key']
  end

  def consumer_secret
    hook.access_token
  end
end
