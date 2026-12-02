require 'rails_helper'

RSpec.describe 'Year in review API', type: :request do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }

  describe 'GET /api/v2/accounts/:account_id/year_in_review' do
    it 'returns unauthorized for unauthenticated users' do
      get "/api/v2/accounts/#{account.id}/year_in_review"

      expect(response).to have_http_status(:unauthorized)
    end

    it 'returns the 2026 review for the current user in the requested time zone' do
      create(:conversation, account: account, assignee: agent, created_at: Time.utc(2026, 1, 1, 2))
      create(:conversation, account: account, assignee: agent, created_at: Time.utc(2025, 12, 31, 20))

      get "/api/v2/accounts/#{account.id}/year_in_review",
          params: { timezone: 'Asia/Kolkata' },
          headers: agent.create_new_auth_token,
          as: :json

      expect(response).to have_http_status(:success)
      body = response.parsed_body
      expect(body['year']).to eq(2026)
      expect(body['total_conversations']).to eq(2)
    end

    it 'falls back to UTC for an unknown time zone' do
      create(:conversation, account: account, assignee: agent, created_at: Time.utc(2025, 12, 31, 20))

      get "/api/v2/accounts/#{account.id}/year_in_review",
          params: { timezone: 'Mars/Olympus' },
          headers: agent.create_new_auth_token,
          as: :json

      expect(response.parsed_body['total_conversations']).to eq(0)
    end
  end
end
