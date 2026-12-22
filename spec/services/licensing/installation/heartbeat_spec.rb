require 'rails_helper'

RSpec.describe Licensing::Installation::Heartbeat, :installation_license do
  let(:url) { 'https://license.vendor.test/heartbeat' }

  before do
    enable_installation_licensing!
    Licensing::Installation.install!(sign_license)
  end

  around { |example| ClimateControl.modify(LICENSE_HEARTBEAT_URL: url) { example.run } }

  it 'is only configured when LICENSE_HEARTBEAT_URL is set' do
    expect(described_class).to be_configured
    ClimateControl.modify(LICENSE_HEARTBEAT_URL: nil) { expect(described_class).not_to be_configured }
  end

  it 'sends aggregate counts and no conversation content' do
    stub = stub_request(:post, url).with do |req|
      body = JSON.parse(req.body)
      body.keys.sort == %w[installation_id license_id license_state sent_at usage version] &&
        body['usage'].keys.sort == %w[accounts agents inboxes messages]
    end.to_return(status: 200, body: '{}')

    described_class.new.perform
    expect(stub).to have_been_requested
    expect(InstallationState.instance.last_heartbeat_status).to eq('ok:200')
  end

  it 'installs a renewed license returned by the server' do
    renewed = sign_license('license_id' => 'lic_renewed', 'issued_at' => 1.minute.from_now.iso8601)
    stub_request(:post, url).to_return(status: 200, body: { license: renewed }.to_json)

    described_class.new.perform
    expect(InstallationState.instance.license_id).to eq('lic_renewed')
    expect(InstallationLicenseEvent.where(event_type: 'license_installed').last.data['source']).to eq('heartbeat')
  end

  it 'ignores a license that is not signed by the vendor key' do
    forged = Licensing::Installation::Token.sign(license_payload('license_id' => 'lic_evil', 'issued_at' => 1.minute.from_now.iso8601),
                                                 OpenSSL::PKey.generate_key('ED25519'))
    stub_request(:post, url).to_return(status: 200, body: { license: forged }.to_json)

    described_class.new.perform
    expect(InstallationState.instance.license_id).to eq('lic_test')
  end

  it 'never raises or affects the license when the server is unreachable' do
    stub_request(:post, url).to_timeout

    expect { described_class.new.perform }.not_to raise_error
    expect(InstallationState.instance.last_heartbeat_status).to start_with('error:')
    expect(Licensing::Installation.refresh_status!.state).to eq('active')
  end
end
