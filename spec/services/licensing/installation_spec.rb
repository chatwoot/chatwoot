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

  describe 'bootstrapping the first account, before any license has ever been installed' do
    it 'lets Installation::OnboardingController create the first account while provisioning' do
      expect(status.state).to eq('missing')
      expect { described_class.check!(:create_account) }.to raise_error(CustomExceptions::License::InstallationInvalid)

      expect(described_class.provision { described_class.check!(:create_account) }).to be(true)
    end

    it 'still refuses every other action, and account creation outside provisioning' do
      expect { described_class.check!(:add_agent) }.to raise_error(CustomExceptions::License::InstallationInvalid)
      expect { described_class.check!(:create_account) }.to raise_error(CustomExceptions::License::InstallationInvalid)
    end

    it 'stops applying once a license has ever been installed, even if it is now broken' do
      described_class.install!(sign_license('expires_at' => 1.hour.ago.iso8601, 'not_before' => 1.day.ago.iso8601, 'grace_days' => 0))
      expect(status.state).to eq('expired')

      expect { described_class.provision { described_class.check!(:create_account) } }
        .to raise_error(CustomExceptions::License::InstallationInvalid)
    end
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

  describe 'key rotation' do
    it 'accepts licenses signed by any trusted public key and rejects unknown ones' do
      old_key = OpenSSL::PKey.generate_key('ED25519')
      described_class.public_key_pem = [old_key.public_to_pem, license_key.public_to_pem]
      described_class.reset_cache!

      expect(described_class.install!(Licensing::Installation::Token.sign(license_payload, old_key)).state).to eq('active')
      expect(described_class.install!(sign_license('issued_at' => 1.minute.from_now.iso8601)).state).to eq('active')

      stranger = OpenSSL::PKey.generate_key('ED25519')
      expect { described_class.install!(Licensing::Installation::Token.sign(license_payload('issued_at' => 2.minutes.from_now.iso8601), stranger)) }
        .to raise_error(Licensing::Installation::Token::Invalid, /signature/)
    end
  end

  describe '.banner' do
    it 'is nil when licensing is off, healthy, or blocking' do
      disable_installation_licensing!
      expect(described_class.banner).to be_nil

      enable_installation_licensing!
      expect(described_class.banner).to be_nil # missing license: the middleware handles that, not a banner

      described_class.install!(sign_license)
      expect(described_class.banner).to be_nil
    end

    it 'warns before expiry and during grace' do
      described_class.install!(sign_license('expires_at' => 5.days.from_now.iso8601))
      expect(described_class.banner).to include(state: 'expiring', days_left: 5)

      described_class.install!(sign_license('issued_at' => 1.minute.from_now.iso8601, 'not_before' => 40.days.ago.iso8601,
                                            'expires_at' => 2.days.ago.iso8601))
      expect(described_class.banner).to include(state: 'grace', grace_ends_at: 5.days.from_now.to_date.iso8601)
    end

    # Default license limits (spec/support/installation_license_helper.rb): accounts 2, agents 5,
    # inboxes 3, messages 10.
    it 'warns once a metric is close to its limit, and flags it separately once at the limit' do
      described_class.install!(sign_license)
      allow(AccountUser).to receive(:count).and_return(4) # 4/5 = 80%, below the 90% threshold
      described_class.consume!(:messages, 9) # 9/10 = 90%, right at the threshold

      expect(described_class.banner[:quotas]).to contain_exactly(
        { metric: 'messages', used: 9, limit: 10, at_limit: false }
      )

      allow(AccountUser).to receive(:count).and_return(5) # 5/5 = 100%
      expect(described_class.banner[:quotas]).to include(
        { metric: 'agents', used: 5, limit: 5, at_limit: true },
        { metric: 'messages', used: 9, limit: 10, at_limit: false }
      )
    end

    it 'never warns about an unlimited metric, and is silent while the license itself is blocking' do
      described_class.install!(sign_license('limits' => { 'messages' => 10 })) # agents/inboxes/accounts left unlimited
      allow(AccountUser).to receive(:count).and_return(10_000)
      expect(described_class.quota_alerts).to eq([])

      described_class.consume!(:messages, 10)
      expect(described_class.quota_alerts).to contain_exactly(metric: 'messages', used: 10, limit: 10, at_limit: true)

      travel_to(100.days.from_now) { expect(described_class.quota_alerts).to eq([]) } # expired: check! already blocks everything
    end
  end
end
