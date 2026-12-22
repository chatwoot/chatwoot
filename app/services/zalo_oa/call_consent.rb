# Permission to call a customer through the OA by phone (Zalo Cloud Connect). Asking costs the OA 440đ
# per request and the customer has 24 hours to answer; once they allow it, the OA may call them for free
# for 30 days. Zalo keeps the state, so it is read live instead of being stored on the contact.
class ZaloOa::CallConsent
  class InvalidRequest < StandardError; end

  REASON_CODES = [101, 103, 105, 106, 107].freeze
  CALL_TYPES = %w[audio video audio_and_video].freeze
  # Zalo codes that describe a state rather than a failure.
  REQUEST_STATES = { 0 => 'pending', 2 => 'pending', 8 => 'pending', 1 => 'allowed' }.freeze
  CHECK_STATES = { 0 => 'allowed', 1 => 'allowed', 2 => 'pending', 8 => 'pending', 3 => 'rejected', 4 => 'blocked',
                   9 => 'not_interacted', 16 => 'expired', 20 => 'none', 21 => 'calls_off' }.freeze

  pattr_initialize [:inbox!, :contact!]

  def status
    result = ZaloOa::CallClient.check_call_consent(access_token, phone)
    { status: state_for(CHECK_STATES, result), expires_at: expiry(result[:expired_time]) }
  end

  def request(reason_code:, call_type:)
    raise InvalidRequest, I18n.t('errors.zalo_oa.call_consent.invalid_reason') unless REASON_CODES.include?(reason_code.to_i)
    raise InvalidRequest, I18n.t('errors.zalo_oa.call_consent.invalid_call_type') unless CALL_TYPES.include?(call_type)

    result = ZaloOa::CallClient.request_call_consent(access_token, phone: phone, call_type: call_type, reason_code: reason_code.to_i)
    { status: state_for(REQUEST_STATES, result), expires_at: nil }
  end

  private

  def phone
    @phone ||= ZaloOa::Zbs::SendTemplateService.normalize_phone(contact.phone_number) ||
               raise(InvalidRequest, I18n.t('errors.zalo_oa.call_consent.phone_invalid', phone: contact.phone_number.to_s))
  end

  def access_token
    inbox.channel.valid_access_token
  end

  def state_for(states, result)
    states[result[:code]] || raise(ZaloOa::Client::Error.new(result[:message], code: result[:code]))
  end

  # Zalo gives expiry in milliseconds.
  def expiry(milliseconds)
    Time.zone.at(milliseconds / 1000).iso8601 if milliseconds.positive?
  end
end
