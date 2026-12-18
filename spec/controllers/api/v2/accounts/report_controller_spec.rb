require 'rails_helper'

RSpec.describe 'Reports API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let!(:user) { create(:user, account: account) }
  let!(:inbox) { create(:inbox, account: account) }
  let(:inbox_member) { create(:inbox_member, user: user, inbox: inbox) }
  let(:default_timezone) { 'UTC' }
  let(:start_of_today) { Time.current.in_time_zone(default_timezone).beginning_of_day.to_i }
  let(:end_of_today) { Time.current.in_time_zone(default_timezone).end_of_day.to_i }
  let(:params) { { timezone_offset: Time.zone.utc_offset } }
  let(:new_account) { create(:account) }

  before do
    create_list(:conversation, 10, account: account, inbox: inbox,
                                   assignee: user, created_at: Time.current.in_time_zone(default_timezone).to_date)
  end

  describe 'GET /api/v2/accounts/:account_id/reports' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        get "/api/v2/accounts/#{account.id}/reports"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:params) do
        super().merge(
          metric: 'conversations_count',
          type: :account,
          since: start_of_today.to_s,
          until: end_of_today.to_s
        )
      end

      it 'returns unauthorized for agents' do
        get "/api/v2/accounts/#{account.id}/reports",
            params: params,
            headers: agent.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:unauthorized)
      end

      it 'return timeseries metrics' do
        get "/api/v2/accounts/#{account.id}/reports",
            params: params,
            headers: admin.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)
        json_response = response.parsed_body

        current_day_metric = json_response.select { |x| x['timestamp'] == start_of_today }
        expect(current_day_metric.length).to eq(1)
        expect(current_day_metric[0]['value']).to eq(10)
      end
    end
  end

  describe 'GET /api/v2/accounts/:account_id/reports/conversations_summary (deprecated)' do
    let(:url) { "/api/v2/accounts/#{account.id}/reports/conversations_summary" }
    let(:period) { { since: start_of_today, until: end_of_today } }

    it 'returns the period and account-wide totals in the released CSV layout' do
      get url, params: period, headers: admin.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq('text/csv')
      expect(response.headers['Content-Disposition']).to eq('attachment; filename=conversations_summary_report.csv')
      rows = CSV.parse(response.body, skip_blanks: true)
      expect(rows.first).to eq(["Reporting period #{Time.zone.today} to #{Time.zone.today}"])
      expect(rows.second).to eq(['Conversations', 'Messages received', 'Messages sent', 'Avg first response time',
                                 'Avg resolution time', 'Resolution count', 'Avg customer waiting time'])
      expect(rows.third).to eq(%w[10 0 0 N/A N/A 0 N/A])
    end

    it 'requires reports permission' do
      get url, params: period, headers: agent.create_new_auth_token
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'GET /api/v2/accounts/:account_id/reports/conversations' do
    context 'when it is an authenticated user' do
      it 'return conversation metrics in account level' do
        unassigned_conversation = create(:conversation, account: account, inbox: inbox,
                                                        assignee: nil, created_at: Time.zone.today)
        unassigned_conversation.save!

        get "/api/v2/accounts/#{account.id}/reports/conversations",
            params: {
              type: :account
            },
            headers: admin.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)
        json_response = response.parsed_body

        expect(json_response['open']).to eq(11)
        expect(json_response['unattended']).to eq(11)
        expect(json_response['unassigned']).to eq(1)
      end

      it 'return conversation metrics for user in account level' do
        create_list(:conversation, 2, account: account, inbox: inbox,
                                      assignee: admin, created_at: Time.zone.today)
        create_list(:conversation, 2, account: new_account, inbox: inbox,
                                      assignee: admin, created_at: Time.zone.today)

        get "/api/v2/accounts/#{account.id}/reports/conversations",
            params: {
              type: :agent
            },
            headers: admin.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)

        json_response = response.parsed_body
        expect(json_response.blank?).to be false
        user_metrics = json_response.find { |item| item['name'] == admin[:name] }
        expect(user_metrics.present?).to be true

        expect(user_metrics['metric']['open']).to eq(2)
        expect(user_metrics['metric']['unattended']).to eq(2)
      end
    end

    context 'when an agent1 associated to conversation having first reply from agent2' do
      let(:listener) { ReportingEventListener.instance }
      let(:account) { create(:account) }
      let(:agent2) { create(:user, account: account, role: :agent) }

      it 'returns unattended conversation count zero for agent1' do
        create(:inbox_member, user: agent, inbox: inbox)
        create(:inbox_member, user: agent2, inbox: inbox)
        conversation = create(:conversation, account: account,
                                             inbox: inbox, assignee: agent2)

        create(:message, message_type: 'incoming', content: 'Hi',
                         account: account, inbox: inbox,
                         conversation: conversation)
        first_reply_message = create(:message, message_type: 'outgoing', content: 'Hi',
                                               account: account, inbox: inbox, sender: agent2,
                                               conversation: conversation)

        event = Events::Base.new('first.reply.created', Time.zone.now, message: first_reply_message)
        listener.first_reply_created(event)

        conversation.assignee_id = agent.id
        conversation.save!

        get "/api/v2/accounts/#{account.id}/reports/conversations",
            params: {
              type: :agent
            },
            headers: admin.create_new_auth_token,
            as: :json

        json_response = response.parsed_body
        user_metrics = json_response.find { |item| item['name'] == agent[:name] }
        expect(user_metrics.present?).to be true

        expect(user_metrics['metric']['open']).to eq(1)
        expect(user_metrics['metric']['unattended']).to eq(0)
      end
    end
  end

  describe 'GET /api/v2/accounts/:account_id/reports/summary' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        get "/api/v2/accounts/#{account.id}/reports/summary"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:params) do
        super().merge(
          type: :account,
          since: start_of_today.to_s,
          until: end_of_today.to_s
        )
      end

      it 'returns unauthorized for agents' do
        get "/api/v2/accounts/#{account.id}/reports/summary",
            params: params,
            headers: agent.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:unauthorized)
      end

      it 'returns summary metrics' do
        get "/api/v2/accounts/#{account.id}/reports/summary",
            params: params,
            headers: admin.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)
        json_response = response.parsed_body

        expect(json_response['conversations_count']).to eq(10)
      end
    end
  end

  describe 'GET /api/v2/accounts/:account_id/reports/bot_summary' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        get "/api/v2/accounts/#{account.id}/reports/bot_summary"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:params) do
        super().merge(
          type: :account,
          since: start_of_today.to_s,
          until: end_of_today.to_s
        )
      end

      it 'returns unauthorized for agents' do
        get "/api/v2/accounts/#{account.id}/reports/bot_summary",
            params: params,
            headers: agent.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:unauthorized)
      end

      it 'returns bot summary metrics' do
        get "/api/v2/accounts/#{account.id}/reports/bot_summary",
            params: params,
            headers: admin.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)
        json_response = response.parsed_body

        expect(json_response['bot_resolutions_count']).to eq(0)
        expect(json_response['bot_handoffs_count']).to eq(0)
      end
    end
  end

  describe 'GET /api/v2/accounts/:account_id/reports/drilldown' do
    let(:params) do
      super().merge(
        metric: 'conversations_count',
        type: :account,
        since: start_of_today.to_s,
        until: end_of_today.to_s,
        bucket_timestamp: start_of_today.to_s,
        group_by: 'day'
      )
    end

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        get "/api/v2/accounts/#{account.id}/reports/drilldown"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      it 'returns unauthorized for agents' do
        get "/api/v2/accounts/#{account.id}/reports/drilldown",
            params: params,
            headers: agent.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:unauthorized)
      end

      it 'returns drilldown records for the selected bucket' do
        get "/api/v2/accounts/#{account.id}/reports/drilldown",
            params: params,
            headers: admin.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)
        json_response = response.parsed_body

        expect(json_response['meta']['metric']).to eq('conversations_count')
        expect(json_response['meta']['record_type']).to eq('conversation')
        expect(json_response['meta']['total_count']).to eq(10)
        expect(json_response['payload'].first['conversation']).to include('display_id', 'contact_name', 'inbox_name')
      end

      it 'returns unprocessable entity for missing bucket timestamp' do
        get "/api/v2/accounts/#{account.id}/reports/drilldown",
            params: params.except(:bucket_timestamp),
            headers: admin.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:unprocessable_entity)
      end

      it 'returns unprocessable entity for invalid bucket timestamp' do
        get "/api/v2/accounts/#{account.id}/reports/drilldown",
            params: params.merge(bucket_timestamp: 'abc'),
            headers: admin.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:unprocessable_entity)
      end

      it 'returns unprocessable entity for bucket timestamp outside the requested range' do
        get "/api/v2/accounts/#{account.id}/reports/drilldown",
            params: params.merge(bucket_timestamp: end_of_today.to_s),
            headers: admin.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:unprocessable_entity)
      end

      it 'returns drilldown records for a partial first weekly bucket' do
        range_start = Time.zone.local(2026, 5, 20, 12)
        range_end = Time.zone.local(2026, 5, 27, 12)
        week_start = range_start.beginning_of_week(:sunday)

        get "/api/v2/accounts/#{account.id}/reports/drilldown",
            params: params.merge(
              since: range_start.to_i.to_s,
              until: range_end.to_i.to_s,
              bucket_timestamp: week_start.to_i.to_s,
              group_by: 'week'
            ),
            headers: admin.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)
      end

      it 'returns unprocessable entity for unsupported drilldown type' do
        get "/api/v2/accounts/#{account.id}/reports/drilldown",
            params: params.merge(type: :unsupported),
            headers: admin.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:unprocessable_entity)
      end
    end

    context 'with an hourly inbox traffic bucket' do
      let(:bucket_start) { Time.utc(2026, 5, 20, 4, 30) }
      let(:headers) { admin.create_new_auth_token }
      let(:traffic_params) do
        {
          type: :inbox, id: inbox.id, group_by: 'hour', timezone_offset: 5.5, business_hours: false,
          since: (bucket_start - 1.hour).to_i, until: (bucket_start + 2.hours).to_i
        }
      end

      it 'returns only conversations created in the selected hour and inbox' do
        conversation = create(:conversation, account: account, inbox: inbox, created_at: bucket_start)
        create(:conversation, account: account, inbox: inbox, created_at: bucket_start + 1.hour)
        create(:conversation, account: account, created_at: bucket_start)
        query = traffic_params.merge(metric: 'conversations_count')

        get "/api/v2/accounts/#{account.id}/reports", params: query, headers: headers
        bucket = response.parsed_body.find { |point| point['timestamp'] == bucket_start.to_i }
        expect(bucket['value']).to eq(1)

        get "/api/v2/accounts/#{account.id}/reports/drilldown",
            params: query.merge(bucket_timestamp: bucket['timestamp']), headers: headers

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body['meta']['total_count']).to eq(bucket['value'])
        expect(response.parsed_body['payload'].map { |record| record['conversation']['id'] }).to eq([conversation.id])
      end

      it 'returns resolutions recorded in the selected hour even for conversations created earlier' do
        conversation = create(:conversation, account: account, inbox: inbox, created_at: bucket_start - 1.day)
        create(:reporting_event, account: account, inbox: inbox, conversation: conversation, name: :conversation_resolved, created_at: bucket_start)
        create(:reporting_event, account: account, inbox: inbox, name: :conversation_resolved, created_at: bucket_start + 1.hour)
        create(:reporting_event, account: account, name: :conversation_resolved, created_at: bucket_start)
        query = traffic_params.merge(metric: 'resolutions_count')

        get "/api/v2/accounts/#{account.id}/reports", params: query, headers: headers
        bucket = response.parsed_body.find { |point| point['timestamp'] == bucket_start.to_i }
        expect(bucket['value']).to eq(1)

        get "/api/v2/accounts/#{account.id}/reports/drilldown",
            params: query.merge(bucket_timestamp: bucket['timestamp']), headers: headers

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body['meta']['total_count']).to eq(bucket['value'])
        expect(response.parsed_body['payload'].map { |record| record['conversation']['id'] }).to eq([conversation.id])
      end
    end
  end

  describe 'GET /api/v2/accounts/:account_id/reports/agents' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        get "/api/v2/accounts/#{account.id}/reports/agents.csv"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:params) do
        super().merge(
          since: 30.days.ago.to_i.to_s,
          until: end_of_today.to_s
        )
      end

      it 'returns unauthorized for agents' do
        get "/api/v2/accounts/#{account.id}/reports/agents.csv",
            params: params,
            headers: agent.create_new_auth_token

        expect(response).to have_http_status(:unauthorized)
      end

      it 'returns summary' do
        get "/api/v2/accounts/#{account.id}/reports/agents.csv",
            params: params,
            headers: admin.create_new_auth_token

        expect(response).to have_http_status(:success)
      end

      it 'prepends a UTF-8 BOM so that spreadsheet applications detect the encoding' do
        get "/api/v2/accounts/#{account.id}/reports/agents.csv",
            params: params,
            headers: admin.create_new_auth_token

        expect(response).to have_http_status(:success)
        expect(response.headers['Content-Type']).to eq('text/csv')
        expect(response.body.bytes[0..2]).to eq([0xEF, 0xBB, 0xBF])
        expect(CSV.parse(response.body.delete_prefix("\xEF\xBB\xBF")).first).to be_present
      end
    end

    context 'when an agent has access to multiple accounts' do
      let(:account1) { create(:account) }
      let(:account2) { create(:account) }

      let(:params) do
        super().merge(
          type: :agent,
          since: 30.days.ago.to_i.to_s,
          until: end_of_today.to_s
        )
      end

      it 'returns agent metrics from the current account' do
        admin1 = create(:user, account: account1, role: :administrator)
        inbox1 = create(:inbox, account: account1)
        inbox2 = create(:inbox, account: account2)

        create(:account_user, user: admin1, account: account2)
        create(:conversation, account: account1, inbox: inbox1,
                              assignee: admin1, created_at: Time.zone.today - 2.days)
        create(:conversation, account: account2, inbox: inbox2,
                              assignee: admin1, created_at: Time.zone.today - 2.days)

        get "/api/v2/accounts/#{account1.id}/reports/summary",
            params: params.merge({ id: admin1.id }),
            headers: admin1.create_new_auth_token

        expect(response).to have_http_status(:success)

        json_response = response.parsed_body
        expect(json_response['conversations_count']).to eq(1)
      end
    end
  end

  describe 'GET /api/v2/accounts/:account_id/reports/inboxes' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        get "/api/v2/accounts/#{account.id}/reports/inboxes"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:params) do
        super().merge(
          since: 30.days.ago.to_i.to_s,
          until: end_of_today.to_s
        )
      end

      it 'returns unauthorized for inboxes' do
        get "/api/v2/accounts/#{account.id}/reports/inboxes",
            params: params,
            headers: agent.create_new_auth_token

        expect(response).to have_http_status(:unauthorized)
      end

      it 'returns summary' do
        get "/api/v2/accounts/#{account.id}/reports/inboxes",
            params: params,
            headers: admin.create_new_auth_token

        expect(response).to have_http_status(:success)
      end
    end
  end

  describe 'GET /api/v2/accounts/:account_id/reports/labels' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        get "/api/v2/accounts/#{account.id}/reports/labels.csv"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:params) do
        super().merge(
          since: 30.days.ago.to_i.to_s,
          until: end_of_today.to_s
        )
      end

      it 'returns unauthorized for labels' do
        get "/api/v2/accounts/#{account.id}/reports/labels.csv",
            params: params,
            headers: agent.create_new_auth_token

        expect(response).to have_http_status(:unauthorized)
      end

      it 'returns summary' do
        get "/api/v2/accounts/#{account.id}/reports/labels.csv",
            params: params,
            headers: admin.create_new_auth_token

        expect(response).to have_http_status(:success)
      end
    end
  end

  describe 'GET /api/v2/accounts/:account_id/reports/teams' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        get "/api/v2/accounts/#{account.id}/reports/teams.csv"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:params) do
        super().merge(
          since: 30.days.ago.to_i.to_s,
          until: end_of_today.to_s
        )
      end

      it 'returns unauthorized for teams' do
        get "/api/v2/accounts/#{account.id}/reports/teams.csv",
            params: params,
            headers: agent.create_new_auth_token

        expect(response).to have_http_status(:unauthorized)
      end

      it 'returns summary' do
        get "/api/v2/accounts/#{account.id}/reports/teams.csv",
            params: params,
            headers: admin.create_new_auth_token

        expect(response).to have_http_status(:success)
      end
    end
  end

  describe 'GET /api/v2/accounts/:account_id/reports/conversation_traffic' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        get "/api/v2/accounts/#{account.id}/reports/conversation_traffic.csv"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:params) do
        super().merge(
          since: 7.days.ago.to_i.to_s,
          until: end_of_today.to_s
        )
      end

      it 'returns unauthorized' do
        get "/api/v2/accounts/#{account.id}/reports/conversation_traffic.csv",
            params: params,
            headers: agent.create_new_auth_token

        expect(response).to have_http_status(:unauthorized)
      end

      it 'returns values' do
        get "/api/v2/accounts/#{account.id}/reports/conversation_traffic.csv",
            params: params,
            headers: admin.create_new_auth_token

        expect(response).to have_http_status(:success)
      end
    end
  end

  describe 'GET /api/v2/accounts/:account_id/reports/bot_metrics' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        get "/api/v2/accounts/#{account.id}/reports/bot_metrics"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:params) do
        super().merge(
          since: 7.days.ago.to_i.to_s,
          until: end_of_today.to_s
        )
      end

      it 'returns unauthorized if the user is an agent' do
        get "/api/v2/accounts/#{account.id}/reports/bot_metrics",
            params: params,
            headers: agent.create_new_auth_token

        expect(response).to have_http_status(:unauthorized)
      end

      it 'returns values' do
        expect(V2::Reports::BotMetricsBuilder).to receive(:new).and_call_original
        get "/api/v2/accounts/#{account.id}/reports/bot_metrics",
            params: params,
            headers: admin.create_new_auth_token

        expect(response).to have_http_status(:success)
        expect(response.parsed_body.keys).to match_array(%w[conversation_count message_count resolution_rate handoff_rate])
      end
    end
  end
end
