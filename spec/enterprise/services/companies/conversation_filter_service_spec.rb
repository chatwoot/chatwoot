require 'rails_helper'

RSpec.describe Companies::ConversationFilterService do
  include_context 'with conversation search queue'

  let(:account) { create(:account) }
  let(:user) { create(:user, account: account, role: :administrator) }
  let(:company) { create(:company, account: account) }
  let(:contact) { create(:contact, account: account, company: company) }
  let!(:inside) { create_list(:conversation, 2, account: account, contact: contact, status: :open, created_at: 1.day.ago) }
  let!(:outside) { create_list(:conversation, 2, account: account, status: :open, created_at: Time.current) }
  let(:client) { instance_double(OpenSearch::Client) }
  let(:params) do
    { payload: [{ attribute_key: 'status', filter_operator: 'equal_to', values: ['open'], query_operator: nil }],
      sort_by: 'created_at_desc' }.with_indifferent_access
  end

  before do
    allow(ChatwootApp).to receive(:advanced_search_allowed?).and_return(true)
    account.enable_features!('advanced_search_conversations')
    allow(Conversation).to receive(:default_per_page).and_return(2)
    allow(Searchkick).to receive(:client).and_return(client)
    allow(client).to receive(:search) do |**args|
      rows = args.fetch(:body).fetch(:from).zero? ? outside : inside
      { '_shards' => { 'failed' => 0 },
        'hits' => { 'total' => { 'value' => 4, 'relation' => 'eq' }, 'hits' => rows.reverse.map { |row| { '_id' => row.id.to_s } } },
        'aggregations' => { 'mine' => { 'doc_count' => 0 }, 'unassigned' => { 'doc_count' => 4 } } }
    end
  end

  it 'keeps company-relative pages and counts on SQL even when account-wide OpenSearch filters are enabled' do
    first = described_class.new(params.merge(page: 1), user, account, company: company).perform
    second = described_class.new(params.merge(page: 2), user, account, company: company).perform

    expect(first[:conversations].map(&:id)).to match_array(inside.map(&:id))
    expect(first[:count][:all_count]).to eq(2)
    expect(second[:conversations]).to be_empty
    expect(second[:count][:all_count]).to eq(2)
    expect(client).not_to have_received(:search)
  end
end
