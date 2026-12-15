require 'rails_helper'

RSpec.describe 'Super Admin Instance status', type: :request do
  let(:super_admin) { create(:super_admin) }

  describe 'GET /super_admin/instance_status' do
    context 'when it is an unauthenticated super admin' do
      it 'returns unauthorized' do
        get '/super_admin/instance_status'
        expect(response).to have_http_status(:redirect)
      end
    end

    context 'when it is an authenticated super admin' do
      it 'shows the instance_status page' do
        sign_in(super_admin, scope: :super_admin)
        get '/super_admin/instance_status'
        expect(response).to have_http_status(:success)
        expect(response.body).to include('Chatwoot version')
        expect(response.body).to include(GIT_HASH)
      end

      it 'flags a placeholder secret key base' do
        allow(Rails.application).to receive(:secret_key_base).and_return('replace_with_lengthy_secure_hex')
        sign_in(super_admin, scope: :super_admin)
        get '/super_admin/instance_status'
        expect(response.body).to include('Secret key base', 'Placeholder')
      end
    end
  end
end
