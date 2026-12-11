require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::Articles::Versions', type: :request do
  let(:account) { create(:account).tap { |account| account.enable_features!('article_version_history') } }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:portal) { create(:portal, account: account) }
  let!(:article) do
    create(:article, account: account, portal: portal, author: admin, title: 'Refund policy', content: '30 days')
  end
  let(:first_version) { article.versions.last }
  let(:versions_url) { "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles/#{article.id}/versions" }

  before do
    article.update!(content: '14 days')
  end

  describe 'GET /versions' do
    it 'lists versions newest first without content' do
      get versions_url, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:success)
      payload = response.parsed_body['payload']
      expect(payload.pluck('id')).to eq(article.versions.pluck(:id))
      expect(payload.first.keys).to contain_exactly('id', 'article_id', 'title', 'created_at', 'user')
    end

    it 'returns unauthorized when the account does not have version history' do
      account.disable_features!('article_version_history')

      get versions_url, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end

    it 'returns unauthorized for an agent without help center access' do
      get versions_url, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end

    it 'returns not found for an article in another account' do
      other_account = create(:account)
      create(:account_user, account: other_account, user: admin, role: :administrator)
      other_portal = create(:portal, account: other_account)

      get "/api/v1/accounts/#{account.id}/portals/#{other_portal.slug}/articles/#{article.id}/versions",
          headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'GET /versions/:id' do
    it 'returns the version with its content' do
      get "#{versions_url}/#{first_version.id}", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:success)
      expect(response.parsed_body['payload']['content']).to eq('30 days')
    end

    it 'returns not found for a version of another article' do
      other_article = create(:article, account: account, portal: portal, author: admin)

      get "#{versions_url}/#{other_article.versions.first.id}", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'POST /versions/:id/restore' do
    it 'loads the version into the draft and returns the article' do
      post "#{versions_url}/#{first_version.id}/restore", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:success)
      payload = response.parsed_body['payload']
      expect(payload['draft_content']).to eq('30 days')
      expect(payload['content']).to eq('14 days')
      expect(article.reload.draft_content).to eq('30 days')
    end

    it 'returns unauthorized for an agent without help center access' do
      post "#{versions_url}/#{first_version.id}/restore", headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(article.reload.draft_content).to be_nil
    end
  end
end
