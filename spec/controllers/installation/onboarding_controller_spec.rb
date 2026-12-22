require 'rails_helper'

RSpec.describe 'Installation::Onboarding API', type: :request do
  let(:super_admin) { create(:super_admin) }

  describe 'GET /installation/onboarding' do
    context 'when TEKOMI_INSTALLATION_ONBOARDING redis key is not set' do
      it 'redirects back' do
        expect(Redis::Alfred.get(Redis::Alfred::TEKOMI_INSTALLATION_ONBOARDING)).to be_nil
        get '/installation/onboarding'
        expect(response).to have_http_status(:redirect)
      end
    end

    context 'when TEKOMI_INSTALLATION_ONBOARDING redis key is set' do
      it 'returns onboarding page' do
        Redis::Alfred.set(Redis::Alfred::TEKOMI_INSTALLATION_ONBOARDING, true)
        get '/installation/onboarding'
        expect(response).to have_http_status(:success)
        Redis::Alfred.delete(Redis::Alfred::TEKOMI_INSTALLATION_ONBOARDING)
      end
    end
  end

  describe 'POST /installation/onboarding' do
    let(:account_builder) { double }

    before do
      allow(AccountBuilder).to receive(:new).and_return(account_builder)
      allow(account_builder).to receive(:perform).and_return(true)
      Redis::Alfred.set(Redis::Alfred::TEKOMI_INSTALLATION_ONBOARDING, true)
    end

    after do
      Redis::Alfred.delete(Redis::Alfred::TEKOMI_INSTALLATION_ONBOARDING)
    end

    context 'when onboarding successfull' do
      it 'deletes the redis key' do
        post '/installation/onboarding', params: { user: {} }
        expect(Redis::Alfred.get(Redis::Alfred::TEKOMI_INSTALLATION_ONBOARDING)).to be_nil
      end
    end

    context 'when onboarding is not successfull' do
      it 'does not deletes the redis key' do
        allow(AccountBuilder).to receive(:new).and_raise('error')
        post '/installation/onboarding', params: { user: {} }
        expect(Redis::Alfred.get(Redis::Alfred::TEKOMI_INSTALLATION_ONBOARDING)).not_to be_nil
      end
    end
  end

  # Caught live, in a real browser, against a real AccountBuilder: the test above mocks
  # AccountBuilder entirely, so it never exercises Account#before_create's licensing hook and
  # missed that the very first account could never actually be created on a licensed build with
  # no license installed yet — the one case Installation::OnboardingController exists for.
  describe 'POST /installation/onboarding end to end, with a real AccountBuilder', :installation_license do
    before { enable_installation_licensing! }

    it 'creates the first account although no license has been installed yet' do
      Redis::Alfred.set(Redis::Alfred::TEKOMI_INSTALLATION_ONBOARDING, true)

      post '/installation/onboarding', params: { user: { name: 'Admin', company: 'Acme', email: 'admin@acme.test', password: 'Password1!' } }

      expect(response).to redirect_to('/')
      expect(Account.sole.name).to eq('Acme')
      expect(Redis::Alfred.get(Redis::Alfred::TEKOMI_INSTALLATION_ONBOARDING)).to be_nil
    end

    it 'refuses a second account the same way, once licensing is enabled and provisioning is over' do
      Licensing::Installation.provision { create(:account) }

      expect { Licensing::Installation.provision { create(:account) } }.not_to raise_error # still bootstrapping: no license yet
      expect(Account.count).to eq(2)
      expect { create(:account) }.to raise_error(CustomExceptions::License::InstallationInvalid) # outside provisioning
    end
  end
end
