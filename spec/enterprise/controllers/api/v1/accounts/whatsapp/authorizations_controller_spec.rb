require 'rails_helper'

RSpec.describe 'Enterprise WhatsApp Authorization API', type: :request do
  let(:account) { create(:account, custom_attributes: { 'plan_name' => 'Hacker' }) }
  let(:administrator) { create(:user, account: account, role: :administrator) }
  let(:signup_params) { { code: 'test_code', business_id: 'test_business_id', waba_id: 'test_waba_id' } }

  before do
    allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(true)
    InstallationConfig.where(name: 'CHATWOOT_CLOUD_PLANS').first_or_create!(value: [{ 'name' => 'Hacker' }])
    account.disable_features!('whatsapp_embedded_signup_inbox_creation')
  end

  describe 'POST /api/v1/accounts/{account.id}/whatsapp/authorization' do
    it 'allows channel creation for a default plan account in its trial period' do
      whatsapp_channel = create(:channel_whatsapp, account: account, validate_provider_config: false, sync_templates: false)
      inbox = create(:inbox, account: account, channel: whatsapp_channel)
      allow(whatsapp_channel).to receive(:inbox).and_return(inbox)

      expect(Whatsapp::EmbeddedSignupService).to receive(:new)
        .and_return(instance_double(Whatsapp::EmbeddedSignupService, perform: whatsapp_channel))

      post "/api/v1/accounts/#{account.id}/whatsapp/authorization",
           params: signup_params, headers: administrator.create_new_auth_token, as: :json

      expect(response).to have_http_status(:success)
    end

    it 'blocks channel creation for a default plan account after its trial period' do
      account.update!(created_at: 16.days.ago)

      expect(Whatsapp::EmbeddedSignupService).not_to receive(:new)

      post "/api/v1/accounts/#{account.id}/whatsapp/authorization",
           params: signup_params, headers: administrator.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end
end
