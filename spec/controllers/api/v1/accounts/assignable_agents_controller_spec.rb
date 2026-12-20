require 'rails_helper'

RSpec.describe 'Assignable Agents API', type: :request do
  let(:account) { create(:account) }
  let(:agent1) { create(:user, account: account, role: :agent) }
  let!(:agent2) { create(:user, account: account, role: :agent) }
  let!(:admin) { create(:user, account: account, role: :administrator) }

  describe 'GET /api/v1/accounts/{account.id}/assignable_agents' do
    let(:inbox1) { create(:inbox, account: account) }
    let(:inbox2) { create(:inbox, account: account) }

    before do
      create(:inbox_member, user: agent1, inbox: inbox1)
      create(:inbox_member, user: agent1, inbox: inbox2)
    end

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        get "/api/v1/accounts/#{account.id}/assignable_agents"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when the user is not part of an inbox' do
      context 'when the user is an admininstrator' do
        it 'returns all assignable inbox members along with administrators' do
          get "/api/v1/accounts/#{account.id}/assignable_agents",
              params: { inbox_ids: [inbox1.id, inbox2.id] },
              headers: admin.create_new_auth_token,
              as: :json

          expect(response).to have_http_status(:success)
          response_data = JSON.parse(response.body, symbolize_names: true)[:payload]
          expect(response_data.size).to eq(2)
          expect(response_data.pluck(:role)).to include('agent', 'administrator')
        end
      end

      context 'when the user is an agent' do
        it 'returns unauthorized' do
          get "/api/v1/accounts/#{account.id}/assignable_agents",
              params: { inbox_ids: [inbox1.id, inbox2.id] },
              headers: agent2.create_new_auth_token,
              as: :json

          expect(response).to have_http_status(:unauthorized)
        end
      end
    end

    context 'when the user is part of the inbox' do
      it 'returns all assignable inbox members along with administrators' do
        get "/api/v1/accounts/#{account.id}/assignable_agents",
            params: { inbox_ids: [inbox1.id, inbox2.id] },
            headers: agent1.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)
        response_data = JSON.parse(response.body, symbolize_names: true)[:payload]
        expect(response_data.size).to eq(2)
        expect(response_data.pluck(:role)).to include('agent', 'administrator')
      end

      context 'with Agent Bots' do
        let!(:account_bot) { create(:agent_bot, account: account, name: 'Account bot') }
        let!(:global_bot) { create(:agent_bot, account: nil, name: 'Global bot') }

        it 'returns accessible agent bots with the AI assignees flag' do
          get "/api/v1/accounts/#{account.id}/assignable_agents",
              params: { inbox_ids: [inbox1.id, inbox2.id], include_ai_assignees: true },
              headers: agent1.create_new_auth_token,
              as: :json

          expect(response).to have_http_status(:success)

          response_data = response.parsed_body['payload']
          expect(response_data.pluck('assignee_type')).to include('User', 'AgentBot')
          expect(response_data.pluck('name')).to include(agent1.name, admin.name, account_bot.name, global_bot.name)
        end
      end
    end

    context 'when the account has many assignable agents' do
      def count_sql_queries
        count = 0
        counter = lambda do |_name, _started, _finished, _id, payload|
          count += 1 unless payload[:cached] || %w[SCHEMA TRANSACTION].include?(payload[:name])
        end
        ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') { yield }
        count
      end

      it 'does not run additional queries per assignable agent' do
        headers = admin.create_new_auth_token
        params = { inbox_ids: [inbox1.id] }

        get "/api/v1/accounts/#{account.id}/assignable_agents", params: params, headers: headers, as: :json

        few_agents_queries = count_sql_queries do
          get "/api/v1/accounts/#{account.id}/assignable_agents", params: params, headers: headers, as: :json
        end
        expect(response).to have_http_status(:success)

        extra_agents = create_list(:user, 10, account: account)
        extra_agents.each { |user| create(:inbox_member, user: user, inbox: inbox1) }

        many_agents_queries = count_sql_queries do
          get "/api/v1/accounts/#{account.id}/assignable_agents", params: params, headers: headers, as: :json
        end
        expect(response).to have_http_status(:success)
        expect(response.parsed_body['payload'].pluck('id')).to match_array([agent1.id, admin.id] + extra_agents.pluck(:id))

        expect(many_agents_queries).to be <= few_agents_queries
      end
    end
  end
end
