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

  describe 'PATCH /api/v1/accounts/{account.id}/billing_trial' do
    it 'changes the trial seats for an administrator' do
      allow(trial_service).to receive(:update_seats)

      patch "/api/v1/accounts/#{account.id}/billing_trial", params: { quantity: 4 }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:success)
      expect(trial_service).to have_received(:update_seats).with(4)
    end

    it 'returns the reason when the seats cannot be changed' do
      allow(trial_service).to receive(:update_seats).and_raise(Enterprise::Billing::TrialService::Error, 'Choose between 1 and 25 seats')

      patch "/api/v1/accounts/#{account.id}/billing_trial", params: { quantity: 40 }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['error']).to eq('Choose between 1 and 25 seats')
    end

    it 'is not available to agents' do
      allow(trial_service).to receive(:update_seats)

      patch "/api/v1/accounts/#{account.id}/billing_trial", params: { quantity: 4 }, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(trial_service).not_to have_received(:update_seats)
    end
  end
end
