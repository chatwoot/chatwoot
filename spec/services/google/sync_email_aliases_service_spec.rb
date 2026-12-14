require 'rails_helper'

RSpec.describe Google::SyncEmailAliasesService do
  let(:channel) do
    create(:channel_email, email: 'support@example.com', provider: 'google', imap_enabled: true,
                           provider_config: { access_token: 'token', refresh_token: 'refresh', expires_on: 1.hour.from_now.utc.to_s })
  end
  let(:send_as) do
    [
      { sendAsEmail: 'support@example.com', isPrimary: true, treatAsAlias: false, verificationStatus: 'accepted' },
      { sendAsEmail: 'Sales@Example.com', isPrimary: false, treatAsAlias: true, verificationStatus: 'accepted' },
      { sendAsEmail: 'external@example.com', isPrimary: false, treatAsAlias: false, verificationStatus: 'accepted' },
      { sendAsEmail: 'pending@example.com', isPrimary: false, treatAsAlias: true, verificationStatus: 'pending' }
    ]
  end

  it 'stores the accepted addresses treated as aliases, other than the inbox email' do
    stub_request(:get, described_class::SEND_AS_URL)
      .with(headers: { 'Authorization' => 'Bearer token' })
      .to_return(status: 200, body: { sendAs: send_as }.to_json, headers: { 'Content-Type' => 'application/json' })

    freeze_time do
      described_class.new(channel: channel).perform

      expect(channel.reload.aliases).to eq(['sales@example.com'])
      expect(channel.aliases_synced_at).to eq(Time.current)
    end
  end

  it 'clears aliases removed from Gmail' do
    channel.update!(aliases: ['old@example.com'])
    stub_request(:get, described_class::SEND_AS_URL)
      .to_return(status: 200, body: { sendAs: [send_as.first] }.to_json, headers: { 'Content-Type' => 'application/json' })

    described_class.new(channel: channel).perform

    expect(channel.reload.aliases).to eq([])
  end

  it 'raises and keeps the stored aliases when Gmail rejects the request' do
    channel.update!(aliases: ['sales@example.com'])
    stub_request(:get, described_class::SEND_AS_URL).to_return(status: 403, body: { error: { status: 'PERMISSION_DENIED' } }.to_json)

    expect { described_class.new(channel: channel).perform }.to raise_error(described_class::SyncFailed, /Gmail sendAs request failed/)
    expect(channel.reload.aliases).to eq(['sales@example.com'])
  end

  it 'raises SyncFailed when Google rejects the token refresh' do
    channel.update!(provider_config: channel.provider_config.merge('expires_on' => 1.hour.ago.utc.to_s))
    stub_request(:post, 'https://oauth2.googleapis.com/token')
      .to_return(status: 400, body: { error: 'invalid_grant' }.to_json, headers: { 'Content-Type' => 'application/json' })

    expect { described_class.new(channel: channel).perform }.to raise_error(described_class::SyncFailed, /OAuth2::Error/)
  end

  it 'raises SyncFailed when Gmail times out' do
    stub_request(:get, described_class::SEND_AS_URL).to_timeout

    expect { described_class.new(channel: channel).perform }.to raise_error(described_class::SyncFailed, /Net::OpenTimeout/)
  end
end
