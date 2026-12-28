require 'rails_helper'

RSpec.describe 'Billing trial API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:trial_service) { instance_double(Enterprise::Billing::TrialService) }

  before do
    allow(Enterprise::Billing::TrialService).to receive(:new).and_return(trial_service)
    allow(trial_service).to receive(:start)
  end

  describe 'POST /api/v1/accounts/{account.id}/billing_trial' do
    it "returns Stripe's add-card page for an administrator" do
      allow(trial_service).to receive(:add_card_url).and_return('https://billing.stripe.com/p/session/test')

      post "/api/v1/accounts/#{account.id}/billing_trial", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:success)
      expect(response.parsed_body['redirect_url']).to eq('https://billing.stripe.com/p/session/test')
    end

    it 'returns the reason when the account is not in a trial without a card' do
      allow(trial_service).to receive(:add_card_url).and_raise(Enterprise::Billing::TrialService::Error, 'Not eligible')

      post "/api/v1/accounts/#{account.id}/billing_trial", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['error']).to eq('Not eligible')
    end

    it 'is not available to agents' do
      allow(trial_service).to receive(:add_card_url)

      post "/api/v1/accounts/#{account.id}/billing_trial", headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(trial_service).not_to have_received(:add_card_url)
    end
  end
end
