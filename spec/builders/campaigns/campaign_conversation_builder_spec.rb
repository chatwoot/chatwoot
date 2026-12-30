require 'rails_helper'

describe Campaigns::CampaignConversationBuilder do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:contact) { create(:contact, account: account, identifier: '123') }
  let(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: inbox) }
  let(:campaign) { create(:campaign, inbox: inbox, account: account, trigger_rules: { url: 'https://test.com' }) }

  before { account.enable_features!('campaigns') }

  describe '#perform' do
    it 'creates a conversation with campaign id and message with campaign message' do
      campaign_conversation = described_class.new(
        contact_inbox_id: contact_inbox.id,
        campaign_display_id: campaign.display_id
      ).perform

      expect(campaign_conversation.campaign_id).to eq(campaign.id)
      expect(campaign_conversation.messages.first.content).to eq(campaign.message)
      expect(campaign_conversation.messages.first.additional_attributes['campaign_id']).to eq(campaign.id)
    end

    it 'marks a visitor contact as a lead' do
      visitor = create(:contact, account: account)
      visitor_contact_inbox = create(:contact_inbox, contact: visitor, inbox: inbox)

      described_class.new(contact_inbox_id: visitor_contact_inbox.id, campaign_display_id: campaign.display_id).perform

      expect(visitor.reload).to be_lead
    end

    it 'will not create a conversation with campaign id if another conversation exists' do
      create(:conversation, contact_inbox_id: contact_inbox.id, inbox: inbox, account: account)
      campaign_conversation = described_class.new(
        contact_inbox_id: contact_inbox.id,
        campaign_display_id: campaign.display_id
      ).perform

      expect(campaign_conversation).to be_nil
    end

    it 'does not create a conversation for a disabled campaign' do
      campaign.update!(enabled: false)

      expect do
        described_class.new(contact_inbox_id: contact_inbox.id, campaign_display_id: campaign.display_id).perform
      end.not_to change(Conversation, :count)
    end

    it 'does not create a conversation when campaigns are disabled for the account' do
      campaign
      account.disable_features!('campaigns')

      expect do
        described_class.new(contact_inbox_id: contact_inbox.id, campaign_display_id: campaign.display_id).perform
      end.not_to change(Conversation, :count)
    end
  end
end
