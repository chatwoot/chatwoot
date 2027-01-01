require 'rails_helper'

describe Sms::FarazSmsService do
  let(:account) { create(:account) }
  let(:sms_channel) do
    create(
      :channel_sms,
      account: account,
      phone_number: '3000505',
      provider: 'farazsms',
      provider_config: { 'api_key' => 'test-api-key', 'number_format' => 'e164' }
    )
  end
  let(:service) { described_class.new(channel: sms_channel) }
  let(:http_response) { double }

  describe '#send_text_message' do
    it 'sends a simple SMS via POST /ws/v1/sms/simple with Api-Key header' do
      allow(HTTParty).to receive(:post).and_return(http_response)
      allow(http_response).to receive_messages(
        success?: true,
        parsed_response: { 'data' => { 'message_id' => 'msg-123' } }
      )

      expect(HTTParty).to receive(:post).with(
        'https://api.farazsms.com/ws/v1/sms/simple',
        headers: {
          'Api-Key' => 'test-api-key',
          'Content-Type' => 'application/json',
          'Accept' => 'application/json'
        },
        body: {
          'line_number' => '3000505',
          'text' => 'Hello from Chatwoot',
          'recipients' => ['+989120000000'],
          'number_format' => 'e164'
        }.to_json
      )

      expect(service.send_text_message('+989120000000', 'Hello from Chatwoot')).to eq('msg-123')
    end
  end

  describe '#send_pattern_message' do
    it 'sends a pattern/OTP SMS via POST /ws/v1/sms/pattern' do
      allow(HTTParty).to receive(:post).and_return(http_response)
      allow(http_response).to receive_messages(
        success?: true,
        parsed_response: { 'data' => { 'message_id' => 'otp-456' } }
      )

      expect(HTTParty).to receive(:post).with(
        'https://api.farazsms.com/ws/v1/sms/pattern',
        headers: {
          'Api-Key' => 'test-api-key',
          'Content-Type' => 'application/json',
          'Accept' => 'application/json'
        },
        body: {
          'code' => 'otp-login',
          'attributes' => { 'code' => '123456' },
          'recipient' => '+989120000000',
          'line_number' => '3000505',
          'number_format' => 'e164'
        }.to_json
      )

      result = service.send_pattern_message('+989120000000', code: 'otp-login', attributes: { 'code' => '123456' })
      expect(result).to eq('otp-456')
    end
  end

  describe '#send_message error handling' do
    it 'marks message as failed when Faraz SMS returns an error' do
      inbox = create(:inbox, channel: sms_channel, account: account)
      conversation = create(:conversation, inbox: inbox, account: account)
      message = create(:message, message_type: :outgoing, content: 'Hello', conversation: conversation, account: account)

      allow(HTTParty).to receive(:post).and_return(http_response)
      allow(http_response).to receive_messages(
        success?: false,
        code: 401,
        body: '{"message":"Invalid Api-Key"}',
        parsed_response: { 'message' => 'Invalid Api-Key' }
      )

      expect(service.send_message('+989120000000', message)).to be_nil
      expect(message.reload.status).to eq('failed')
      expect(message.external_error).to eq('Invalid Api-Key')
    end
  end
end
