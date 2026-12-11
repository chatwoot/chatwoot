# Checks a guarded tool's rules right before its request, against data the provider returns now. The limits come from
# the tool's settings and the values from lookups, never from the model or the customer, so a refused request is not sent.
# A refusal raises Captain::ParamSources::Unavailable, which the tool returns to the model as its result.
class Captain::ToolGuards
  TURNED_OFF = 'This action is turned off for this assistant.'.freeze
  COULD_NOT_CHECK = 'The rules for this action could not be checked.'.freeze

  # fetch takes a URL and returns the response body of a GET request made with the tool's credentials
  def initialize(custom_tool, conversation:, arguments:, store:, fetch:)
    @custom_tool = custom_tool
    @conversation = conversation
    @arguments = arguments
    @store = store
    @fetch = fetch
  end

  def check!
    refuse!(TURNED_OFF, 'limits not set') unless limits.size == @custom_tool.guard_settings.size

    data = lookups
    Array(@custom_tool.guards['rules']).each { |rule| check_rule!(rule, data) }
  end

  # The same conversation, tool and arguments give the same key
  def request_key
    Digest::SHA256.hexdigest([@conversation.id, @custom_tool.id, @arguments.sort.to_h].to_json)
  end

  # The provider runs a request with a repeated key only once
  def request_headers
    header = @custom_tool.guards['idempotency_header']
    header.present? ? { header => request_key } : {}
  end

  private

  def limits
    @limits ||= @custom_tool.settings.slice(*@custom_tool.guard_settings).select { |_name, value| value.is_a?(Integer) }
  end

  def lookups
    context = @arguments.merge('settings' => limits, 'now' => Time.current.to_i)
    @custom_tool.guards.fetch('lookups', {}).to_h do |name, lookup|
      next [name, fetch_json(lookup['url'], context)] if lookup['for_each'].blank?

      items = @store.read(lookup['for_each'])
      refuse!(COULD_NOT_CHECK, "no stored #{lookup['for_each']}") if items.empty?
      [name, items.map { |item| fetch_json(lookup['url'], context.merge('item' => item)) }]
    end
  end

  def fetch_json(template, context)
    url = @custom_tool.render_lookup_url(template, context)
    refuse!(COULD_NOT_CHECK, 'lookup left the tool origin') unless same_origin?(url)

    JSON.parse(@fetch.call(url))
  rescue SafeFetch::Error, JSON::ParserError => e
    refuse!(COULD_NOT_CHECK, "lookup failed: #{e.class}")
  end

  def same_origin?(url)
    lookup = URI.parse(url)
    endpoint = URI.parse(@custom_tool.build_request_url(@arguments))
    lookup.scheme == 'https' && [lookup.scheme, lookup.host, lookup.port] == [endpoint.scheme, endpoint.host, endpoint.port]
  rescue URI::InvalidURIError
    false
  end

  # A value of the wrong type in the data fails the search, which reads as a value that could not be checked
  def check_rule!(rule, data)
    value = begin
      JMESPath.search(rule['value'], data)
    rescue JMESPath::Errors::Error
      nil
    end
    refuse!(COULD_NOT_CHECK, "#{rule['value']} is not a number") unless value.is_a?(Numeric)
    refuse!(rule['reason'], "#{rule['check']} #{rule['limit']} failed") unless passes?(rule['check'], value, limits.fetch(rule['limit']))
  end

  def passes?(check, value, limit)
    case check
    when 'at_most' then value <= limit
    when 'under' then value < limit
    when 'within_days' then value >= limit.days.ago.to_i
    end
  end

  def refuse!(reason, detail)
    Rails.logger.info("[Captain::ToolGuards] #{@custom_tool.slug} refused for conversation #{@conversation.id}: #{detail}")
    raise Captain::ParamSources::Unavailable,
          "Not done: #{reason} The request was not sent, so nothing changed. Do not tell the customer it was done. " \
          'Offer to hand the conversation to a support agent.'
  end
end
