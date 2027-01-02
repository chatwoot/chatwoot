require 'rails_helper'

describe Labels::UpdateService do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:label) { create(:label, account: account) }
  let(:contact) { conversation.contact }

  before do
    conversation.label_list.add(label.title)
    conversation.save!

    contact.label_list.add(label.title)
    contact.save!
  end

  describe '#perform' do
    it 'updates associated conversations/contacts labels' do
      expect(conversation.label_list).to eq([label.title])
      expect(contact.label_list).to eq([label.title])

      rename_label

      expect(conversation.reload.label_list).to eq(['updated-label-title'])
      expect(contact.reload.label_list).to eq(['updated-label-title'])
    end

    it 'does not run conversation automations for a label rename' do
      condition = { 'attribute_key' => 'labels', 'filter_operator' => 'equal_to', 'values' => [label.title] }
      action = { 'action_name' => 'send_message', 'action_params' => ['Thanks!'] }
      rule = create(:automation_rule, account: account, event_name: 'conversation_updated', conditions: [condition], actions: [action])
      service = instance_double(AutomationRules::ActionService, perform: true)
      allow(AutomationRules::ActionService).to receive(:new).and_return(service)

      perform_enqueued_jobs(only: EventDispatcherJob) { rename_label }

      expect(rule.reload.conditions.first['values']).to eq(['updated-label-title'])
      expect(conversation.reload.label_list).to eq(['updated-label-title'])
      expect(service).not_to have_received(:perform)

      perform_enqueued_jobs(only: EventDispatcherJob) { conversation.update!(priority: :high) }

      expect(service).to have_received(:perform).once
    end

    it 'renames only label conditions and actions in this account' do
      condition = { 'attribute_key' => 'labels', 'filter_operator' => 'equal_to', 'values' => [label.title, 'other'] }
      action = { 'action_name' => 'add_label', 'action_params' => [label.title] }
      message = { 'action_name' => 'send_message', 'action_params' => [label.title] }
      rule = create(:automation_rule, account: account, conditions: [condition], actions: [action, message])
      macro = create(:macro, account: account, actions: [{ 'action_name' => 'remove_label', 'action_params' => [label.title] }])
      other_macro = create(:macro, account: create(:account), actions: [action])

      rename_label

      expect(rule.reload.conditions.first['values']).to eq(%w[updated-label-title other])
      expect(rule.actions.first['action_params']).to eq(['updated-label-title'])
      expect(rule.actions.last).to eq(message)
      expect(macro.reload.actions.first['action_params']).to eq(['updated-label-title'])
      expect(other_macro.reload.actions).to eq([action])
    end

    it 'updates both filter formats without changing unrelated values' do
      condition = { 'attribute_key' => 'labels', 'filter_operator' => 'equal_to', 'values' => [label.title] }
      content = condition.merge('attribute_key' => 'content')
      filter = create(:custom_filter, account: account, query: { payload: [condition, content] })
      legacy = create(:custom_filter, account: account, query: { labels: [label.title], status: 'open' })

      rename_label

      expect(filter.reload.query['payload'].first['values']).to eq(['updated-label-title'])
      expect(filter.query['payload'].last).to eq(content)
      expect(legacy.reload.query).to eq('labels' => ['updated-label-title'], 'status' => 'open')
    end

    it 'refreshes each affected folder type once for its owner' do
      owner = create(:user, account: account)
      other = create(:user, account: account)
      query = { labels: [label.title] }
      create_list(:custom_filter, 2, account: account, user: owner, query: query)
      create(:custom_filter, account: account, user: owner, filter_type: :contact, query: query)
      create(:custom_filter, account: account, user: other, query: { labels: ['other'] })
      allow(ActionCableBroadcastJob).to receive(:perform_later)

      rename_label

      %w[conversation contact].each do |type|
        expect(ActionCableBroadcastJob).to have_received(:perform_later).with(
          [owner.pubsub_token], 'custom_filters.updated', { account_id: account.id, filter_type: type }
        ).once
      end
    end

    it 'invalidates the saved query at the filter limit without allowing another filter' do
      account.enable_features!(:unread_count_for_filters)
      stub_const('Limits::MAX_CUSTOM_FILTERS_PER_USER', 1)
      user = create(:user, account: account)
      filter = create(:custom_filter, account: account, user: user, query: { labels: [label.title] })
      store = Conversations::UnreadCounts::FilteredCountStore

      expect { rename_label }.to change { store.filter_version(account_id: account.id, filter_id: filter.id) }.by(1)
      expect(filter.reload.query['labels']).to eq(['updated-label-title'])
      expect(build(:custom_filter, account: account, user: user)).not_to be_valid
    end
  end

  def rename_label
    described_class.new(new_label_title: 'updated-label-title', old_label_title: label.title, account_id: account.id).perform
  end
end
