require 'rails_helper'

describe Whatsapp::MessagingAccountAccessService do
  let(:channel) { create(:channel_whatsapp, provider: 'whatsapp_cloud', validate_provider_config: false, sync_templates: false) }
  let(:service) { described_class.new(channel, '123456789') }
  let(:debug_token_url) { %r{https://graph\.facebook\.com/v\d+\.\d+/debug_token} }
  let(:messaging_target_ids) { ['123456789'] }
  let(:debug_token_body) do
    {
      data: {
        is_valid: true,
        granular_scopes: [
          { scope: 'whatsapp_business_management', target_ids: %w[123456789 555000111] },
          { scope: 'whatsapp_business_messaging', target_ids: messaging_target_ids }
        ]
      }
    }
  end

  before do
    stub_request(:get, debug_token_url)
      .to_return(status: 200, body: debug_token_body.to_json, headers: { 'Content-Type' => 'application/json' })
  end

  it 'allows a Messaging account the token can send through' do
    expect(service.can_send?).to be(true)
  end

  context 'when the token can read the account but only send through another one' do
    let(:messaging_target_ids) { ['555000111'] }

    it 'denies it and does not ask Meta again for the same token' do
      expect(service.can_send?).to be(false)
      expect(described_class.new(channel, '123456789').can_send?).to be(false)

      expect(a_request(:get, debug_token_url)).to have_been_made.once
    end

    it 'asks Meta again once the token is rotated' do
      service.can_send?
      channel.update!(provider_config: channel.provider_config.merge('api_key' => 'rotated_key'))

      described_class.new(channel, '123456789').can_send?

      expect(a_request(:get, debug_token_url)).to have_been_made.twice
    end
  end

  context 'when Meta cannot describe the token' do
    before do
      stub_request(:get, debug_token_url).to_return(status: 500, body: { error: { message: 'An unknown error has occurred.' } }.to_json)
    end

    it 'denies it but asks Meta again within the hour' do
      expect(service.can_send?).to be(false)

      denied_key = Redis::Alfred.with { |redis| redis.keys("WHATSAPP_MESSAGING_ACCOUNT_DENIED::#{channel.id}::*").first }
      expect(Redis::Alfred.ttl(denied_key)).to be_between(1, 1.hour.to_i)
    end
  end

  context 'when the inbox was set up manually with the customer’s own Meta app' do
    let(:channel) do
      create(:channel_whatsapp, provider: 'whatsapp_cloud', validate_provider_config: false, sync_templates: false,
                                provider_config: { 'source' => 'manual_setup_v2', 'app_secret' => 'customer_app_secret' })
    end

    before do
      stub_request(:get, %r{https://graph\.facebook\.com/v\d+\.\d+/app\z})
        .to_return(status: 200, body: { id: 'customer_app_id' }.to_json, headers: { 'Content-Type' => 'application/json' })
    end

    it 'inspects the token with that app' do
      expect(service.can_send?).to be(true)

      expect(a_request(:get, debug_token_url).with(query: hash_including(access_token: 'customer_app_id|customer_app_secret'))).to have_been_made
    end
  end
end
