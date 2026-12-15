require 'rails_helper'

RSpec.describe 'Installation::Onboarding API', type: :request do
  let(:super_admin) { create(:super_admin) }

  describe 'GET /installation/onboarding' do
    context 'when CHATWOOT_INSTALLATION_ONBOARDING redis key is not set' do
      it 'redirects back' do
        expect(Redis::Alfred.get(Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING)).to be_nil
        get '/installation/onboarding'
        expect(response).to have_http_status(:redirect)
      end
    end

    context 'when CHATWOOT_INSTALLATION_ONBOARDING redis key is set' do
      it 'returns onboarding page' do
        Redis::Alfred.set(Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING, true)
        get '/installation/onboarding'
        expect(response).to have_http_status(:success)
        Redis::Alfred.delete(Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING)
      end
    end

    context 'when CHATWOOT_INSTALLATION_ONBOARDING redis key is set and only regular users exist' do
      it 'returns onboarding page' do
        create(:user)
        Redis::Alfred.set(Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING, true)
        get '/installation/onboarding'
        expect(response).to have_http_status(:success)
        expect(Redis::Alfred.get(Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING)).not_to be_nil
        Redis::Alfred.delete(Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING)
      end
    end

    context 'when CHATWOOT_INSTALLATION_ONBOARDING redis key is set and a super admin exists' do
      it 'redirects back and clears the redis key' do
        super_admin
        Redis::Alfred.set(Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING, true)
        get '/installation/onboarding'
        expect(response).to redirect_to('/')
        expect(Redis::Alfred.get(Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING)).to be_nil
      end
    end
  end

  describe 'POST /installation/onboarding' do
    let(:account_builder) { double }
    let(:onboarding_user_params) { { name: 'Admin', company: 'Acme', email: 'admin@example.com', password: 'Password1!' } }

    before do
      allow(AccountBuilder).to receive(:new).and_return(account_builder)
      allow(account_builder).to receive(:perform).and_return(true)
      allow(ChatwootHub).to receive(:register_instance).and_return(true)
      Redis::Alfred.set(Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING, true)
    end

    after do
      Redis::Alfred.delete(Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING)
    end

    context 'when onboarding successfull' do
      it 'deletes the redis key' do
        post '/installation/onboarding', params: { user: {} }
        expect(Redis::Alfred.get(Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING)).to be_nil
      end

      it 'will not call register instance when checkboxes are unchecked' do
        post '/installation/onboarding', params: { user: {} }
        expect(ChatwootHub).not_to have_received(:register_instance)
      end

      it 'will call register instance when checkboxes are checked' do
        post '/installation/onboarding', params: { user: {}, subscribe_to_updates: 1 }
        expect(ChatwootHub).to have_received(:register_instance)
      end
    end

    context 'when redis key is not set' do
      it 'redirects back without creating an account or user' do
        Redis::Alfred.delete(Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING)
        post '/installation/onboarding', params: { user: onboarding_user_params }
        expect(response).to redirect_to('/')
        expect(AccountBuilder).not_to have_received(:new)
      end
    end

    context 'when no users exist' do
      it 'creates the super admin and account' do
        allow(AccountBuilder).to receive(:new).and_call_original
        expect do
          post '/installation/onboarding', params: { user: onboarding_user_params }
        end.to change(SuperAdmin, :count).by(1).and change(Account, :count).by(1)
        expect(response).to redirect_to('/')
        expect(Redis::Alfred.get(Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING)).to be_nil
      end
    end

    context 'when only regular users exist' do
      it 'creates the super admin and account' do
        create(:user)
        allow(AccountBuilder).to receive(:new).and_call_original
        expect do
          post '/installation/onboarding', params: { user: onboarding_user_params }
        end.to change(SuperAdmin, :count).by(1).and change(Account, :count).by(1)
        expect(response).to redirect_to('/')
        expect(Redis::Alfred.get(Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING)).to be_nil
      end
    end

    context 'when a super admin already exists' do
      it 'does not create an account or user and clears the redis key' do
        super_admin
        expect do
          post '/installation/onboarding', params: { user: onboarding_user_params }
        end.to not_change(User, :count).and not_change(Account, :count)
        expect(response).to redirect_to('/')
        expect(AccountBuilder).not_to have_received(:new)
        expect(Redis::Alfred.get(Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING)).to be_nil
      end
    end

    context 'when onboarding is not successfull' do
      it 'does not deletes the redis key' do
        allow(AccountBuilder).to receive(:new).and_raise('error')
        post '/installation/onboarding', params: { user: {} }
        expect(Redis::Alfred.get(Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING)).not_to be_nil
      end
    end
  end
end
