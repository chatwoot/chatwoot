module Enterprise::Whatsapp::Providers::WhatsappCloudService
  # Calls API + the call_permission_request interactive message both require Graph
  # API v17+; OSS phone_id_path is locked at v13.0 for legacy /messages compatibility.
  # Use the configured global version (defaulting to v22.0) for call-flow endpoints.
  WHATSAPP_CALLING_API_VERSION_FALLBACK = 'v22.0'.freeze

  include Enterprise::Whatsapp::Providers::WhatsappCloudCallSettings

  def pre_accept_call(call_id, sdp_answer)
    call_api('pre_accept_call', call_action_body(call_id, 'pre_accept', sdp_answer))
  end

  # record: true asks Meta to record (and transcribe, when the inbox does) after its spoken announcement
  def accept_call(call_id, sdp_answer, record: false)
    call_api('accept_call', call_action_body(call_id, 'accept', sdp_answer).merge(capture_params(record)))
  end

  def reject_call(call_id)
    call_api('reject_call', call_action_body(call_id, 'reject'))
  end

  def terminate_call(call_id)
    call_api('terminate_call', call_action_body(call_id, 'terminate'))
  end

  def send_call_permission_request(recipient, body_text = I18n.t('conversations.messages.whatsapp.call_permission_request_body'))
    response = HTTParty.post(
      "#{calls_phone_id_path}/messages", headers: api_headers, body: permission_request_body(recipient, body_text)
    )

    unless response.success?
      Rails.logger.error "[WHATSAPP CALL] send_call_permission_request failed: status=#{response.code} body=#{response.body}"
      return nil
    end

    response.parsed_response
  end

  def initiate_call(recipient, sdp_offer, record: false)
    response = HTTParty.post(
      "#{calls_phone_id_path}/calls", headers: api_headers, body: initiate_call_body(recipient, sdp_offer, record)
    )
    process_initiate_call_response(response)
  end

  private

  def calls_phone_id_path
    base = ENV.fetch('WHATSAPP_CLOUD_BASE_URL', 'https://graph.facebook.com')
    version = GlobalConfigService.load('WHATSAPP_API_VERSION', WHATSAPP_CALLING_API_VERSION_FALLBACK)
    "#{base}/#{version}/#{whatsapp_channel.provider_config['phone_number_id']}"
  end

  def call_action_body(call_id, action, sdp_answer = nil)
    body = { messaging_product: 'whatsapp', call_id: call_id, action: action }
    body[:session] = { sdp: sdp_answer, sdp_type: 'answer' } if sdp_answer
    body
  end

  def call_api(action_name, body)
    url = "#{calls_phone_id_path}/calls"
    Rails.logger.info "[WHATSAPP CALL] #{action_name} POST #{url} body=#{body.except(:session).to_json}"
    response = HTTParty.post(url, headers: api_headers, body: body.to_json)
    Rails.logger.error "[WHATSAPP CALL] #{action_name} failed: status=#{response.code} body=#{response.body}" unless response.success?
    response.success?
  end

  def permission_request_body(recipient, body_text)
    {
      messaging_product: 'whatsapp', recipient_type: 'individual', **recipient_params(recipient),
      type: 'interactive',
      interactive: {
        type: 'call_permission_request',
        action: { name: 'call_permission_request' },
        body: { text: body_text }
      }
    }.to_json
  end

  def initiate_call_body(recipient, sdp_offer, record)
    {
      messaging_product: 'whatsapp', **call_recipient_params(recipient), action: 'connect',
      session: { sdp: sdp_offer, sdp_type: 'offer' }, **capture_params(record)
    }.to_json
  end

  # Meta delivers each one after the call through the call_recording_available / call_transcription_available webhooks.
  # With both, callers hear one combined announcement built from the recording object.
  def capture_params(record)
    return {} unless record

    announcement = {
      status: 'ENABLED',
      purpose: whatsapp_channel.call_recording_purpose,
      announcement_language: whatsapp_channel.call_recording_announcement_language
    }
    params = { recording: announcement }
    params[:transcription] = announcement if whatsapp_channel.transcription_enabled?
    params
  end

  def call_recipient_params(recipient)
    recipient.to_s.match?(RegexHelper::WHATSAPP_BSUID_REGEX) ? { recipient: recipient } : { to: recipient }
  end

  def process_initiate_call_response(response)
    return response.parsed_response if response.success?

    Rails.logger.error "[WHATSAPP CALL] initiate_call failed: status=#{response.code} body=#{response.body}"
    parsed = response.parsed_response.is_a?(Hash) ? response.parsed_response : {}
    error = parsed['error'].is_a?(Hash) ? parsed['error'] : {}
    error_code = error['code']
    error_msg = meta_error_message(error, 'Failed to initiate call')

    raise Voice::CallErrors::NoCallPermission, error_msg if error_code == Voice::CallErrors::NO_CALL_PERMISSION_CODE

    raise Voice::CallErrors::CallFailed, error_msg
  end

  # Meta often returns a blank error_user_msg (e.g. code 131044 business-eligibility);
  # an empty string is truthy, so `||` would surface it. Prefer the first non-blank field.
  def meta_error_message(error, default)
    error['error_user_msg'].presence || error['message'].presence || error['error_user_title'].presence || default
  end
end
