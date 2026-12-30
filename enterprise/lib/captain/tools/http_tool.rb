require 'agents'

class Captain::Tools::HttpTool < Captain::Tools::BasePublicTool
  # Limit response size to prevent memory exhaustion and match LLM token limits
  # 1MB of text ≈ 250K tokens, which exceeds most LLM context windows
  MAX_RESPONSE_SIZE = 1.megabyte
  # Customer details Chatwoot sends with every request. They are dropped on a redirect to another origin, like credentials.
  PERSONAL_HEADERS = %w[X-Chatwoot-Contact-Email X-Chatwoot-Contact-Phone X-Chatwoot-Verified-Email].freeze
  # Failures that can come after the server received the request, so a tool that changes data may have run
  UNREAD_ANSWER_ERRORS = [Net::ReadTimeout, Net::WriteTimeout, Net::HTTPBadResponse, IOError, OpenSSL::SSL::SSLError, Errno::ECONNABORTED,
                          Errno::ECONNRESET, Errno::EPIPE, Errno::ETIMEDOUT, Zlib::Error, SafeFetch::FileTooLargeError].freeze

  def initialize(assistant, custom_tool)
    @custom_tool = custom_tool
    super(assistant)
  end

  attr_reader :custom_tool

  # Whether the model sees and fills a verified parameter. Each subclass answers for the user it serves.
  def self.model_fills_verified_values?
    false
  end

  # Each subclass decides the arguments for the user it serves, and can add to the result
  def perform(tool_context, **params)
    arguments = arguments_for(tool_context, params)
    annotate(request(tool_context, arguments), tool_context, params)
  rescue Captain::ParamSources::Unavailable => e
    failure_result(e.message, tool_context.state)
  end

  def read_only?
    @custom_tool.http_method == 'GET'
  end

  def for_copilot
    @custom_tool.tool(@assistant, base_class: Captain::Tools::CopilotHttpTool)
  end

  private

  def arguments_for(_tool_context, _params)
    raise NotImplementedError, "#{self.class} must decide the arguments for the user it serves"
  end

  def annotate(result, _tool_context, _params)
    result
  end

  # The request and its response formatting are rescued here. An error in the steps around them, such as reading the
  # verified email afterwards, must not read as a failed request, which the model could retry after a write happened.
  def request(tool_context, params)
    url = @custom_tool.build_request_url(params)
    body = @custom_tool.build_request_body(params)
    response_body = execute_http_request(url, body, tool_context)
    @custom_tool.format_response(response_body)
  rescue StandardError => e
    Rails.logger.error("HttpTool execution error for #{@custom_tool.slug}: #{e.class} - #{e.message}")
    # A response body means the server accepted the request, so only its formatting failed
    may_have_run = !read_only? && (response_body || answer_unread?(e))
    failure_result(may_have_run ? OUTCOME_UNKNOWN : 'An error occurred while executing the request', tool_context.state)
  end

  # SafeFetch wraps connection errors and keeps the original as the cause. It marks the ones from before the request was
  # sent, except on connections that ssrf_filter opens. Those use no proxy, so only the TLS handshake can fail this way,
  # and OpenSSL names SSL_connect in those errors.
  def answer_unread?(error)
    error = error.cause if error.is_a?(SafeFetch::FetchError)
    return false if error.is_a?(SafeFetch::RequestNotSent)

    UNREAD_ANSWER_ERRORS.any? { |error_class| error.is_a?(error_class) } && error.message.exclude?('SSL_connect')
  end

  # Route through SafeFetch so custom tool requests share the app's centralized HTTP
  # fetching (resolution, timeouts, response size limits, and redirect handling).
  def execute_http_request(url, body, tool_context)
    # Templates can change the URL when rendered, so the final URL is checked before any credentials are sent
    raise ArgumentError, 'Custom tool requests must use HTTPS' unless URI.parse(url).scheme == 'https'

    json_body = body unless @custom_tool.http_method == 'GET'
    auth_headers = @custom_tool.build_auth_headers

    response_body = +''
    SafeFetch.fetch(
      url,
      method: @custom_tool.http_method.downcase.to_sym,
      body: json_body,
      headers: request_headers(tool_context, json_body, auth_headers),
      sensitive_headers: auth_headers.keys + @custom_tool.headers.keys + PERSONAL_HEADERS,
      http_basic_authentication: @custom_tool.build_basic_auth_credentials,
      max_bytes: MAX_RESPONSE_SIZE,
      validate_content_type: false
    ) { |result| response_body = result.tempfile.read }
    response_body
  end

  def request_headers(tool_context, json_body, auth_headers)
    headers = @custom_tool.headers.merge(auth_headers)
    headers.merge!(@custom_tool.build_metadata_headers(tool_context&.state || {}))
    # The contact email can be typed by anyone, so the email the customer verified travels in its own header.
    # The admin test request runs without a conversation, so it has no customer to look up.
    verified_email = Captain::ParamSources.stored_verified_email(find_conversation(tool_context.state)) if tool_context
    headers['X-Chatwoot-Verified-Email'] = verified_email if verified_email
    headers['Content-Type'] = 'application/json' if json_body.present?
    headers
  end
end
