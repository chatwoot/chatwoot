require 'rails_helper'

describe Labels::UpdateService do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:label) { create(:label, account: account) }
  let(:contact) { conversation.contact }
  let(:user) { create(:user, account: account) }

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

      described_class.new(
        new_label_title: 'updated-label-title',
        old_label_title: label.title,
        account_id: account.id
      ).perform

      expect(conversation.reload.label_list).to eq(['updated-label-title'])
      expect(contact.reload.label_list).to eq(['updated-label-title'])
    end

    it 'updates label references in automation rules, macros and saved filters' do
      old_title = label.title
      automation_rule = create(
        :automation_rule,
        account: account,
        conditions: [
          { 'attribute_key' => 'labels', 'filter_operator' => 'equal_to', 'values' => [old_title], 'query_operator' => nil }
        ],
        actions: [{ 'action_name' => 'add_label', 'action_params' => [old_title] }]
      )
      macro = create(
        :macro,
        account: account,
        actions: [{ 'action_name' => 'remove_label', 'action_params' => [old_title] }]
      )
      custom_filter = create(
        :custom_filter,
        account: account,
        user: user,
        query: {
          'payload' => [
            { 'attribute_key' => 'labels', 'filter_operator' => 'equal_to', 'values' => [old_title], 'query_operator' => nil }
          ]
        }
      )
      legacy_custom_filter = create(
        :custom_filter,
        account: account,
        user: user,
        query: { 'labels' => [old_title], 'status' => 'open' }
      )

      described_class.new(
        new_label_title: 'updated-label-title',
        old_label_title: old_title,
        account_id: account.id
      ).perform

      expect(automation_rule.reload.conditions.first['values']).to eq(['updated-label-title'])
      expect(automation_rule.actions.first['action_params']).to eq(['updated-label-title'])
      expect(macro.reload.actions.first['action_params']).to eq(['updated-label-title'])
      expect(custom_filter.reload.query['payload'].first['values']).to eq(['updated-label-title'])
      expect(legacy_custom_filter.reload.query['labels']).to eq(['updated-label-title'])
    end
  end
end
