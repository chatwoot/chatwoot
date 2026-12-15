require 'rails_helper'

RSpec.describe Shopify::OfflineToken do
  include_context 'with Shopify credential encryption'

  let(:shop) { "offline-token-#{SecureRandom.hex(6)}.myshopify.com" }
  let(:hook) do
    create(:integrations_hook, :shopify, reference_id: shop, access_token: 'old-token', shopify_refresh_token: 'old-refresh',
                                         settings: {
                                           access_token_expires_at: 30.seconds.from_now.to_i,
                                           refresh_token_expires_at: 1.day.from_now.to_i,
                                           installation_id: SecureRandom.uuid
                                         })
  end
  let(:service) { described_class.new(hook: hook) }

  it 'uses the still-valid token while another process renews it' do
    described_class.with_lock(shop) do
      expect(service.access_token).to eq('old-token')
    end
  end

  it 'requires reauthorization when the refresh token has also expired' do
    hook.update!(settings: hook.settings.merge('refresh_token_expires_at' => 1.second.ago.to_i))

    expect { service.access_token }.to raise_error(described_class::ReauthorizationRequired)
  end

  it 'keeps the hook disabled if it is uninstalled during a refresh' do
    allow(service).to receive(:exchange_refresh_token).with('old-refresh') do
      hook.class.find(hook.id).update!(status: :disabled, access_token: nil, shopify_refresh_token: nil, settings: {})
      { 'access_token' => 'new-token', 'refresh_token' => 'new-refresh' }
    end

    expect { service.access_token }.to raise_error(described_class::ReauthorizationRequired)
    expect(hook.reload).to have_attributes(status: 'disabled', access_token: nil, shopify_refresh_token: nil)
  end

  it 'preserves credentials that were replaced during a refresh' do
    allow(service).to receive(:exchange_refresh_token).with('old-refresh') do
      Integrations::Hook.find(hook.id).update!(access_token: 'replacement-token', shopify_refresh_token: 'replacement-refresh')
      { 'access_token' => 'obsolete-token', 'refresh_token' => 'obsolete-refresh' }
    end

    expect { service.access_token }.to raise_error(described_class::Error, /credentials changed/)
    expect(hook.reload).to have_attributes(access_token: 'replacement-token', shopify_refresh_token: 'replacement-refresh')
  end
end
