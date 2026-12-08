require 'rails_helper'

RSpec.describe 'Contact manager data operations', type: :request do
  let(:account) { create(:account) }
  let(:headers) { agent.create_new_auth_token }
  let(:agent) { create(:user) }
  let(:custom_role) { create(:custom_role, account: account, permissions: ['contact_manage']) }

  before { create(:account_user, user: agent, account: account, role: :agent, custom_role: custom_role) }

  it 'allows CSV and exports but hides integration imports' do
    account.enable_features!('data_import')
    create(:data_import, :intercom, account: account, status: :completed)
    get "/api/v1/accounts/#{account.id}/data_imports", headers: headers
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['payload']).to be_empty
    expect(response.parsed_body['integration_imports_enabled']).to be(false)

    post "/api/v1/accounts/#{account.id}/data_exports", headers: headers, params: {}, as: :json
    expect(response).to have_http_status(:ok)

    file = fixture_file_upload(Rails.root.join('spec/assets/contacts.csv'), 'text/csv')
    post "/api/v1/accounts/#{account.id}/data_imports", headers: headers, params: { source_provider: 'csv', import_file: file }
    expect(response).to have_http_status(:ok)

    post "/api/v1/accounts/#{account.id}/data_imports", headers: headers,
                                                        params: { source_provider: 'intercom', access_token: 'test' }, as: :json
    expect(response).to have_http_status(:unauthorized)
  end

  it 'shows occupied account slots without revealing conversations to a contact manager' do
    account.enable_features!('reports')
    path = "/api/v1/accounts/#{account.id}/data_exports"
    options = { data_type: 'conversations' }
    entry = account.data_exports.create!(data_type: 'conversations', name: 'Conversations', export_options: { columns: ['conversation_display_id'] })
    post path, headers: headers, params: options, as: :json
    expect(response).to have_http_status(:unauthorized)
    post "#{path}/preview", headers: headers, params: options, as: :json
    expect(response).to have_http_status(:unauthorized)
    get "#{path}/#{entry.id}/download", headers: headers
    expect(response).to have_http_status(:unauthorized)
    get path, headers: headers, params: { status: 'active' }
    expect(response.parsed_body).to include('payload' => [], 'capacity' => { 'in_use' => 1, 'limit' => 2 })
  end

  it 'reports permission loss when a custom role loses contact access during an export' do
    create(:contact, account: account, email: 'person@example.com')
    post "/api/v1/accounts/#{account.id}/data_exports", headers: headers, params: {}, as: :json
    expect(response).to have_http_status(:ok)
    record = account.data_exports.find(response.parsed_body['id'])
    job = DataExports::ContactsJob.new
    allow(job).to receive(:write_batch).and_wrap_original do |method, *args|
      method.call(*args)
      custom_role.update!(permissions: [])
    end

    expect { job.perform(record, record.active_run_id) }.to raise_error(Pundit::NotAuthorizedError)
    expect(record.reload).to be_failed
    expect(record.error_message).to eq('The requesting user no longer has export access.')
    expect(record.export_file).not_to be_attached
  end
end
