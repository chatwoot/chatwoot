require 'rails_helper'

RSpec.describe 'Year in review API', type: :request do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:account_user) { account.account_users.find_by(user: agent) }

  describe 'GET /api/v2/accounts/:account_id/year_in_review' do
    it 'returns unauthorized for unauthenticated users' do
      get "/api/v2/accounts/#{account.id}/year_in_review"

      expect(response).to have_http_status(:unauthorized)
    end

    it 'returns the pre-built review for the current user without building it' do
      account_user.year_in_reviews.create!(year: 2026, data: { year: 2026, total_conversations: 12 })
      allow(YearInReviewBuilder).to receive(:new)

      get "/api/v2/accounts/#{account.id}/year_in_review", headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:success)
      expect(response.parsed_body).to eq('year' => 2026, 'total_conversations' => 12)
      expect(YearInReviewBuilder).not_to have_received(:new)
    end

    it 'returns not found when the review has not been built' do
      other_account = create(:account)
      create(:account_user, account: other_account, user: agent).year_in_reviews.create!(year: 2026, data: { year: 2026 })
      account_user.year_in_reviews.create!(year: 2025, data: { year: 2025 })

      get "/api/v2/accounts/#{account.id}/year_in_review", headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end
  end
end
