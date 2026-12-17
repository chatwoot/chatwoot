require 'rails_helper'

RSpec.describe 'Super Admin installation license', :installation_license, type: :request do
  let!(:super_admin) { create(:super_admin) }

  before do
    # Frontend assets are not built in the test environment.
    allow_any_instance_of(ActionView::Base).to receive(:vite_javascript_tag).and_return('') # rubocop:disable RSpec/AnyInstance
    allow_any_instance_of(ActionView::Base).to receive(:vite_client_tag).and_return('') # rubocop:disable RSpec/AnyInstance
  end

  describe 'GET /super_admin/installation_license' do
    it 'redirects unauthenticated users' do
      get '/super_admin/installation_license'
      expect(response).to have_http_status(:redirect)
    end

    it 'says licensing is not required when the build has no public key' do
      sign_in(super_admin, scope: :super_admin)
      get '/super_admin/installation_license'
      expect(response).to have_http_status(:success)
      expect(response.body).to include('does not require an installation license')
    end

    it 'shows the state, usage and installation id when licensing is enabled' do
      enable_installation_licensing!
      sign_in(super_admin, scope: :super_admin)
      get '/super_admin/installation_license'
      expect(response).to have_http_status(:success)
      expect(response.body).to include('missing', InstallationState.instance.installation_id)
    end

    it 'shows the expiry banner during the grace period' do
      enable_installation_licensing!
      Licensing::Installation.install!(sign_license('expires_at' => 2.days.ago.iso8601, 'not_before' => 40.days.ago.iso8601))
      sign_in(super_admin, scope: :super_admin)
      get '/super_admin/installation_license'
      expect(response.body).to include('has expired')
    end
  end

  describe 'POST /super_admin/installation_license' do
    before do
      enable_installation_licensing!
      sign_in(super_admin, scope: :super_admin)
    end

    it 'installs a valid license' do
      post '/super_admin/installation_license', params: { license_text: sign_license }
      expect(response).to redirect_to('/super_admin/installation_license')
      expect(Licensing::Installation.refresh_status!.state).to eq('active')
      expect(InstallationLicenseEvent.last.data['source']).to start_with('super_admin:')
    end

    it 'rejects a forged license without changing the current one' do
      post '/super_admin/installation_license', params: { license_text: sign_license.sub(/.\z/, 'x') }
      expect(flash[:alert]).to include('rejected')
      expect(Licensing::Installation.refresh_status!.state).to eq('missing')
    end
  end

  describe 'tenant creation' do
    before { sign_in(super_admin, scope: :super_admin) }

    it 'is blocked for the partner when licensing is enabled' do
      enable_installation_licensing!
      get '/super_admin/accounts/new'
      expect(response).to redirect_to('/super_admin/accounts')
    end

    it 'is untouched when licensing is not enabled' do
      get '/super_admin/accounts/new'
      expect(response).to have_http_status(:success)
    end
  end
end
