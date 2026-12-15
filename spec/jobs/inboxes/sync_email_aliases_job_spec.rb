require 'rails_helper'

RSpec.describe Inboxes::SyncEmailAliasesJob do
  let(:service) { instance_double(Google::SyncEmailAliasesService, perform: true) }
  let(:google_channel) { create(:channel_email, provider: 'google', imap_enabled: true, provider_config: { access_token: 'token' }) }

  before do
    allow(Google::SyncEmailAliasesService).to receive(:new).and_return(service)
  end

  it 'syncs aliases for a google channel' do
    described_class.perform_now(google_channel)

    expect(Google::SyncEmailAliasesService).to have_received(:new).with(channel: google_channel)
  end

  it 'skips channels that are not google' do
    described_class.perform_now(create(:channel_email))

    expect(Google::SyncEmailAliasesService).not_to have_received(:new)
  end

  it 'skips channels that need reauthorization' do
    allow(google_channel).to receive(:reauthorization_required?).and_return(true)

    described_class.perform_now(google_channel)

    expect(Google::SyncEmailAliasesService).not_to have_received(:new)
  end

  it 'skips channels of suspended accounts' do
    google_channel.account.update!(status: :suspended)

    described_class.perform_now(google_channel)

    expect(Google::SyncEmailAliasesService).not_to have_received(:new)
  end
end
