require 'rails_helper'
require 'rack/mock'

# The middleware is defined in config/initializers/installation_license.rb.
RSpec.describe InstallationLicenseMiddleware, :installation_license do
  let(:app) { ->(_env) { [200, { 'Content-Type' => 'text/plain' }, ['app']] } }
  let(:middleware) { described_class.new(app) }

  def call(path, headers = {})
    status, response_headers, body = middleware.call(Rack::MockRequest.env_for(path, headers))
    [status, response_headers, body.each.to_a.join]
  end

  context 'when the build has no license key (SaaS/dev)' do
    it 'never interferes' do
      expect(call('/api/v1/profile').first).to eq(200)
    end
  end

  context 'when licensing is enabled' do
    before { enable_installation_licensing! }

    it 'blocks API calls with a JSON 402 and the license state header when unlicensed' do
      status, headers, body = call('/api/v1/profile', 'HTTP_ACCEPT' => 'application/json')
      expect(status).to eq(402)
      expect(headers['X-License-State']).to eq('missing')
      expect(JSON.parse(body)).to include('code' => 'installation_license_invalid', 'state' => 'missing')
    end

    it 'blocks pages with an HTML 402 that shows the installation id' do
      status, headers, body = call('/')
      expect(status).to eq(402)
      expect(headers['Content-Type']).to include('text/html')
      expect(body).to include(InstallationState.instance.installation_id)
    end

    it 'blocks webhooks and websockets as well' do
      expect(call('/webhooks/telegram/abc').first).to eq(402)
      expect(call('/cable').first).to eq(402)
    end

    it 'keeps health, Super Admin and static assets reachable so a license can be installed' do
      %w[/health /super_admin/sign_in /super_admin/installation_license /vite/assets/a.js /vite-dev/assets/a.css /packs/a.js
         /installation/onboarding /brand-assets/logo.png /favicon.ico].each do |path|
        expect(call(path).first).to eq(200), "#{path} should be reachable"
      end
    end

    it 'still blocks "/" itself, but points a first-run install at onboarding instead of leaving it a dead end' do
      _status, _headers, body = call('/')
      expect(body).not_to include('Create the admin account') # no onboarding pending: no link

      Redis::Alfred.set(Redis::Alfred::TEKOMI_INSTALLATION_ONBOARDING, true)
      status, _headers, body = call('/')
      expect(status).to eq(402) # "/" itself stays blocked...
      expect(body).to include('/installation/onboarding', 'Create the admin account') # ...but points the way in
      Redis::Alfred.delete(Redis::Alfred::TEKOMI_INSTALLATION_ONBOARDING)
    end

    it 'does not let look-alike paths through' do
      expect(call('/super_admin_evil').first).to eq(402)
      expect(call('/healthz').first).to eq(402)
    end

    it 'lets everything through while the license is operational (including grace)' do
      Licensing::Installation.install!(sign_license)
      expect(call('/api/v1/profile').first).to eq(200)

      Licensing::Installation.install!(sign_license('issued_at' => 1.minute.from_now.iso8601,
                                                    'not_before' => 40.days.ago.iso8601, 'expires_at' => 2.days.ago.iso8601))
      Licensing::Installation.reset_cache!
      expect(Licensing::Installation.status.state).to eq('grace')
      expect(call('/api/v1/profile').first).to eq(200)
    end

    it 'shuts down once the license is past its grace period' do
      Licensing::Installation.install!(sign_license('not_before' => 60.days.ago.iso8601, 'expires_at' => 30.days.ago.iso8601))
      expect(call('/api/v1/profile').first).to eq(402)
      expect(call('/health').first).to eq(200)
    end

    it 'fails open on internal errors instead of returning a 500' do
      allow(Licensing::Installation).to receive(:status).and_raise(StandardError, 'boom')
      expect(call('/api/v1/profile').first).to eq(200)
    end
  end
end
