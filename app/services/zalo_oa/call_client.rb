# Zalo OA call permission APIs (Zalo Cloud Connect). Their answers come back as `error` codes, and
# several of them are states rather than failures (1 already allowed, 2 request sent, 8 waiting for
# the customer), so these return the code instead of raising like ZaloOa::Client does.
class ZaloOa::CallClient
  class << self
    def request_call_consent(access_token, phone:, call_type:, reason_code:)
      response = HTTParty.post(
        "#{ZaloOa::Client::API_BASE}/v2.0/oa/call/requestconsent",
        headers: { 'access_token' => access_token, 'Content-Type' => 'application/json' },
        body: { phone: phone, call_type: call_type, reason_code: reason_code }.to_json
      )
      result(response)
    end

    def check_call_consent(access_token, phone)
      response = HTTParty.get(
        "#{ZaloOa::Client::API_BASE}/v2.0/oa/call/checkconsent",
        headers: { 'access_token' => access_token },
        query: { data: { phone: phone }.to_json }
      )
      result(response)
    end

    private

    def result(response)
      body = response.parsed_response
      raise ZaloOa::Client::Error, "HTTP #{response.code}" unless body.is_a?(Hash)

      { code: body['error'].to_i, message: body['message'].to_s, expired_time: body['expired_time'].to_i }
    end
  end
end
