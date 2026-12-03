require 'rails_helper'

RSpec.describe 'Conversation data exports', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:headers) { admin.create_new_auth_token }
  let(:path) { "/api/v1/accounts/#{account.id}/data_exports" }
  let(:columns) { %w[conversation_display_id status contact_name] }
  let(:options) { { data_type: 'conversations', columns: columns, filters: { priorities: ['none'] } } }

  before { account.enable_features!('reports') }

  it 'rejects the internal conversation ID as a column for new previews and exports' do
    [path, "#{path}/preview"].each do |url|
      post url, params: options.merge(columns: %w[conversation_display_id conversation_id]), headers: headers, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response).not_to conform_request_schema
    end
    expect(account.data_exports).to be_empty
  end

  %w[last_activity_at resolved_at].each do |filter|
    it "rejects #{filter} as a filter for new previews and exports" do
      body = options.merge(filters: { filter => { gte: 1.day.ago.utc.iso8601 } })
      [path, "#{path}/preview"].each do |url|
        post url, params: body, headers: headers, as: :json
        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body.fetch('message')).to include(filter)
        expect(response).not_to conform_request_schema
      end
      expect(account.data_exports).to be_empty
    end
  end

  it 'keeps activity and resolution timestamps selectable as export columns' do
    conversation = create(:conversation, account: account)
    event = account.reporting_events.create!(conversation: conversation, name: 'conversation_resolved', value: 1, event_end_time: 1.minute.ago)
    selected = %w[conversation_display_id last_activity_at last_resolved_at]
    body = options.merge(columns: selected, filters: { created_at: { gte: 1.day.ago.utc.iso8601 } })
    post "#{path}/preview", params: body, headers: headers, as: :json
    expect(response).to have_http_status(:ok)
    row = response.parsed_body.fetch('rows').sole
    expect(row.values_at(*selected)).to eq([conversation.reload.display_id, conversation.last_activity_at.utc.iso8601(6),
                                            event.event_end_time.utc.iso8601(6)])
    post path, params: body, headers: headers, as: :json
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body.dig('export_options', 'columns')).to eq(selected)
  end

  it 'previews the five newest matches without creating an entry or returning a transcript' do
    records = create_list(:conversation, 6, account: account)
    create(:conversation, priority: :high, account: account)
    post "#{path}/preview", params: options.merge(include_message_history: true), headers: headers, as: :json
    expect(response).to have_http_status(:ok)
    expect(response).to conform_schema(200)
    expect(response.parsed_body['rows'].map(&:keys)).to all(eq(columns))
    expect(response.parsed_body['rows'].pluck('conversation_display_id')).to eq(records.last(5).reverse.map { |c| c.reload.display_id })
    expect(response.parsed_body['file_format']).to eq('zip')
    expect(account.data_exports).to be_empty
  end

  it 'queues an attempt, keeps the writer version internal and rejects a third export across both entry points', :aggregate_failures do
    expect { post path, params: options, headers: headers, as: :json }.to have_enqueued_job(DataExports::ConversationsJob)
    expect(response).to conform_schema(200)
    expect(response.parsed_body.fetch('export_options').keys).to contain_exactly('columns', 'filters', 'include_message_history')
    post path, params: {}, headers: headers, as: :json
    expect(response).to have_http_status(:ok)
    post "/api/v1/accounts/#{account.id}/contacts/export", params: {}, headers: headers, as: :json
    expect(response).to have_http_status(:conflict)
    expect(response).to conform_schema(409)
    expect(response.parsed_body).to include('code' => 'export_limit_reached', 'capacity' => { 'limit' => 2, 'in_use' => 2 })
    get path, params: { status: 'active' }, headers: headers
    expect(response.parsed_body['payload'].pluck('data_type')).to eq(%w[contacts conversations])
    expect(response).to conform_schema(200)
  end

  it 'retries a failed entry with a new run token and rejects a healthy attempt' do
    post path, params: options, headers: headers, as: :json
    entry = account.data_exports.last
    run_id = entry.active_run_id
    post "#{path}/#{entry.id}/retry", headers: headers
    expect(response).to have_http_status(:conflict)
    expect(response).to conform_schema(409)
    entry.update!(status: :failed)
    expect { post "#{path}/#{entry.id}/retry", headers: headers }.to have_enqueued_job(DataExports::ConversationsJob)
    expect(response.parsed_body.fetch('id')).to eq(entry.id)
    expect(entry.reload.active_run_id).not_to eq(run_id)
  end

  it 'preserves the unset choice when saved filters are used for another preview' do
    unprioritized = create(:conversation, account: account)
    urgent = create(:conversation, account: account, priority: :urgent)
    create(:conversation, account: account, priority: :low)
    post path, params: options.merge(filters: { priorities: %w[urgent none] }), headers: headers, as: :json
    saved = response.parsed_body.fetch('export_options')
    post "#{path}/preview", params: saved.merge(data_type: 'conversations'), headers: headers, as: :json
    ids = response.parsed_body.fetch('rows').pluck('conversation_display_id')
    expect(ids).to contain_exactly(urgent.reload.display_id, unprioritized.reload.display_id)
  end

  it 'keeps history accessible while a disabled Reports feature blocks new conversation attempts' do
    post path, params: options, headers: headers, as: :json
    entry = account.data_exports.last
    entry.update!(status: :failed)
    account.disable_features!('reports')
    get "#{path}/#{entry.id}", headers: headers
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body.fetch('can_retry')).to be(false)
    post "#{path}/#{entry.id}/retry", headers: headers
    expect(response).to have_http_status(:unauthorized)
    expect(entry.reload).to be_failed
  end

  it 'hides retry in detail and history when the original requester has lost access' do
    requester = create(:user, account: account, role: :administrator)
    post path, params: options, headers: requester.create_new_auth_token, as: :json
    entry = account.data_exports.last
    entry.update!(status: :failed)
    account.account_users.find_by!(user: requester).update!(role: :agent)
    get path, headers: headers
    expect(response.parsed_body.fetch('payload').sole.fetch('can_retry')).to be(false)
    get "#{path}/#{entry.id}", headers: headers
    expect(response.parsed_body.fetch('can_retry')).to be(false)
    post "#{path}/#{entry.id}/retry", headers: headers
    expect(response).to have_http_status(:unauthorized)
  end

  it 'withholds previously published files when their storage service becomes public' do
    entry = account.data_exports.create!(name: 'Legacy contacts', data_type: 'contacts', export_options: { column_names: ['name'] },
                                         status: :completed, completed_at: Time.current, initiated_by: admin)
    entry.export_file.attach(io: StringIO.new('name'), filename: 'contacts.csv', content_type: 'text/csv')
    allow(entry.export_file.blob.service).to receive(:public?).and_return(true)
    get "#{path}/#{entry.id}", headers: headers
    expect(response.parsed_body.fetch('downloadable')).to be(false)
    get "#{path}/#{entry.id}/download", headers: headers
    expect(response).to have_http_status(:not_found)
  end

  it 'rejects internal options, unauthorized accounts and unsupported status filters' do
    post path, params: options.merge(schema_version: 1), headers: headers, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    get path, params: { status: 'unknown' }, headers: headers
    expect(response).to have_http_status(:unprocessable_entity)
    account.disable_features!('reports')
    post path, params: options, headers: headers, as: :json
    expect(response).to have_http_status(:unauthorized)
    post "#{path}/preview", params: options, headers: headers, as: :json
    expect(response).to have_http_status(:unauthorized)
    expect(account.data_exports).to be_empty
  end

  context 'when Sidekiq runs the committed request' do
    self.use_transactional_tests = false

    after do
      account.conversations.destroy_all
      account.contacts.destroy_all
      account.inboxes.destroy_all
      account.destroy!
      admin.destroy!
    end

    it 'retries an existing export with its original resolution and last activity filters' do
      recent = 1.hour.ago
      matched = create(:conversation, account: account, last_activity_at: recent)
      inactive = create(:conversation, account: account, last_activity_at: 3.days.ago)
      create(:conversation, account: account, last_activity_at: recent)
      [matched, inactive].each do |conversation|
        account.reporting_events.create!(conversation: conversation, name: 'conversation_resolved', value: 1, event_end_time: recent)
      end
      bounds = { 'gte' => 1.day.ago.utc.iso8601 }
      saved = { 'schema_version' => 1, 'columns' => ['conversation_display_id'], 'include_message_history' => false,
                'filters' => { 'resolved_at' => bounds, 'last_activity_at' => bounds } }
      entry = account.data_exports.create!(name: 'Saved selection', data_type: 'conversations', initiated_by: admin,
                                           status: :failed, completed_at: recent, export_options: saved)
      perform_enqueued_jobs(only: DataExports::ConversationsJob) do
        post "#{path}/#{entry.id}/retry", headers: headers, as: :json
      end
      expect(response).to have_http_status(:ok)
      expect(entry.reload).to be_completed
      expect(entry.export_options).to eq(saved)
      rows = CSV.parse(entry.export_file.download.delete_prefix("\uFEFF".b), headers: true)
      expect(rows.map { |row| row['conversation_display_id'] }).to eq([matched.reload.display_id.to_s])
    end

    it 'selects matches at job execution and publishes a downloadable CSV' do
      conversation = create(:conversation, account: account, priority: :high)
      post path, params: options, headers: headers, as: :json
      entry = account.data_exports.find(response.parsed_body.fetch('id'))
      conversation.update!(priority: nil)
      perform_enqueued_jobs(only: DataExports::ConversationsJob) do
        perform_enqueued_jobs(only: DataExports::ConversationsJob)
      end
      expect(entry.reload).to be_completed
      rows = CSV.parse(entry.export_file.download.delete_prefix("\uFEFF".b), headers: true)
      expect(rows.headers).not_to include('conversation_id')
      expect(rows.map { |row| row['conversation_display_id'] }).to eq([conversation.reload.display_id.to_s])
      get "#{path}/#{entry.id}/download", headers: headers
      expect(response.parsed_body.fetch('download_url')).to include('/rails/active_storage/disk/')
    end
  end
end
