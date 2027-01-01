class Sms::FarazSmsService
  DEFAULT_API_BASE_URL = 'https://api.farazsms.com'.freeze

  def initialize(channel:)
    @channel = channel
  end

  def send_message(contact_number, message)
    send_simple_sms(contact_number, message.outgoing_content, message)
  end

  def send_text_message(contact_number, message_content)
    send_simple_sms(contact_number, message_content)
  end

  def send_pattern_message(contact_number, code:, attributes:)
    payload = {
      'code' => code.to_s,
      'attributes' => attributes,
      'recipient' => contact_number,
      'line_number' => channel.phone_number
    }
    payload['number_format'] = number_format if number_format.present?

    post_request('/ws/v1/sms/pattern', payload)
  end

  private

  attr_reader :channel

  def send_simple_sms(contact_number, message_content, message = nil)
    payload = {
      'line_number' => channel.phone_number,
      'text' => message_content,
      'recipients' => [contact_number]
    }
    payload['number_format'] = number_format if number_format.present?

    post_request('/ws/v1/sms/simple', payload, message)
  end

  def post_request(path, payload, message = nil)
    response = HTTParty.post(
      "#{api_base_url}#{path}",
      headers: request_headers,
      body: payload.to_json
    )

    if response.success?
      extract_message_id(response.parsed_response)
    else
      handle_error(extract_error_message(response), message)
      nil
    end
  end

  def api_base_url
    configured_url = channel.provider_config['api_base_url']
    (configured_url.presence || DEFAULT_API_BASE_URL).to_s.chomp('/')
  end

  def number_format
    channel.provider_config['number_format']
  end

  def request_headers
    {
      'Api-Key' => channel.provider_config['api_key'],
      'Content-Type' => 'application/json',
      'Accept' => 'application/json'
    }
  end

  def extract_message_id(parsed_response)
    return nil unless parsed_response.is_a?(Hash)

    parsed_response.dig('data', 'message_id') ||
      parsed_response['message_id'] ||
      parsed_response.dig('data', 'id')
  end

  def extract_error_message(response)
    parsed = response.parsed_response
    if parsed.is_a?(Hash)
      parsed['message'] || parsed['error'] || parsed.to_s
    else
      "HTTP #{response.code}: #{response.body}"
    end
  end

  def handle_error(description, message)
    Rails.logger.error("[#{channel.account_id}] Error sending Faraz SMS: #{description}")
    return if message.blank?

    message.external_error = description
    message.status = :failed
    message.save!
  end
end
