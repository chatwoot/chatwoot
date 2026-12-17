require 'rails_helper'

RSpec.describe Licensing::Installation, :installation_license do
  before { enable_installation_licensing! }

  def status = described_class.refresh_status!

  it 'is a no-op when no public key ships with the build' do
    disable_installation_licensing!
    expect(described_class).not_to be_enabled
    expect(described_class.check!(:create_inbox, channel_type: 'Channel::Email')).to be(true)
  end

  it 'blocks everything while no license is installed' do
    expect(status.state).to eq('missing')
    expect { described_class.check!(:send_message) }.to raise_error(CustomExceptions::License::InstallationInvalid)
  end

  it 'installs a valid license and reports it active' do
    described_class.install!(sign_license)
    expect(status.state).to eq('active')
    expect(status.limit('agents')).to eq(5)
    expect(InstallationLicenseEvent.last.event_type).to eq('license_installed')
  end

  it 'rejects a license for another installation' do
    expect { described_class.install!(sign_license('installation_id' => 'inst_other')) }
      .to raise_error(Licensing::Installation::Token::Invalid, /different installation/)
  end

  it 'rejects a license bound to another environment' do
    expect { described_class.install!(sign_license('binding' => { 'hostname' => 'definitely-not-this-host' })) }
      .to raise_error(Licensing::Installation::Token::Invalid, /bound to another environment/)
  end

  it 'refuses to downgrade to an older license' do
    described_class.install!(sign_license('issued_at' => Time.current.iso8601))
    expect { described_class.install!(sign_license('issued_at' => 2.days.ago.iso8601)) }
      .to raise_error(Licensing::Installation::Token::Invalid, /newer license/)
  end

  describe 'lifecycle' do
    it 'warns when close to expiry, then grace, then shuts down' do
      described_class.install!(sign_license('expires_at' => 5.days.from_now.iso8601))
      expect(status.state).to eq('expiring')

      travel_to(6.days.from_now) { expect(status.state).to eq('grace') }
      travel_to(13.days.from_now) do
        expect(status.state).to eq('expired')
        expect { described_class.check!(:create_inbox, channel_type: 'Channel::Email') }
          .to raise_error(CustomExceptions::License::InstallationInvalid)
      end
    end

    it 'is not valid before not_before' do
      described_class.install!(sign_license('not_before' => 2.days.from_now.iso8601))
      expect(status.state).to eq('not_yet_valid')
    end

    it 'does not let a rolled-back clock revive an expired license' do
      described_class.install!(sign_license('expires_at' => 1.day.from_now.iso8601, 'grace_days' => 0))
      travel_to(3.days.from_now) { expect(status.state).to eq('expired') }

      expect(status.state).to eq('expired') # clock is back at "real" now
      expect(InstallationLicenseEvent.where(event_type: 'clock_rollback')).to exist
    end
  end

  describe 'limits' do
    before { described_class.install!(sign_license) }

    it 'caps agents, inboxes and monthly messages' do
      allow(AccountUser).to receive(:count).and_return(5)
      expect { described_class.check!(:add_agent) }.to raise_error(CustomExceptions::License::QuotaExceeded)

      allow(Inbox).to receive(:count).and_return(3)
      expect { described_class.check!(:create_inbox, channel_type: 'Channel::WebWidget') }
        .to raise_error(CustomExceptions::License::QuotaExceeded)

      described_class.consume!(:messages, 10)
      expect { described_class.check!(:send_message) }.to raise_error(CustomExceptions::License::QuotaExceeded)
    end

    it 'gates channels by license features' do
      expect(described_class.check!(:create_inbox, channel_type: 'Channel::ZaloOa')).to be(true)
      expect { described_class.check!(:create_inbox, channel_type: 'Channel::Tiktok') }
        .to raise_error(CustomExceptions::License::FeatureNotIncluded)
    end

    it 'allows account creation only while provisioning, within the limit' do
      expect { described_class.check!(:create_account) }.to raise_error(CustomExceptions::License::InstallationInvalid)
      described_class.provision { expect(described_class.check!(:create_account)).to be(true) }
      allow(Account).to receive(:count).and_return(2)
      described_class.provision { expect { described_class.check!(:create_account) }.to raise_error(CustomExceptions::License::QuotaExceeded) }
    end
  end

  it 'disables public signup while licensing is enabled' do
    expect(GlobalConfigService.account_signup_enabled?).to be(false)
  end
end
