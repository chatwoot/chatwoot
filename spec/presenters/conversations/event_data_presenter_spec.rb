# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Conversations::EventDataPresenter do
  let(:presenter) { described_class.new(conversation) }
  let(:conversation) { create(:conversation) }

  describe '#push_data' do
    let(:expected_data) do
      {
        additional_attributes: {},
        meta: {
          sender: conversation.contact.push_event_data,
          assignee: conversation.assigned_entity&.push_event_data,
          assignee_type: conversation.assignee_type,
          team: conversation.team&.push_event_data,
          hmac_verified: conversation.contact_inbox.hmac_verified,
          participant_ids: []
        },
        id: conversation.display_id,
        messages: [],
        labels: [],
        inbox_id: conversation.inbox_id,
        status: conversation.status,
        contact_inbox: conversation.contact_inbox.as_json(except: :verified_identifier),
        can_reply: conversation.can_reply?,
        channel: conversation.inbox.channel_type,
        timestamp: conversation.last_activity_at.to_i,
        snoozed_until: conversation.snoozed_until,
        custom_attributes: conversation.custom_attributes,
        first_reply_created_at: nil,
        last_message_at: nil,
        contact_last_seen_at: conversation.contact_last_seen_at.to_i,
        agent_last_seen_at: conversation.agent_last_seen_at.to_i,
        created_at: conversation.created_at.to_i,
        updated_at: conversation.updated_at.to_f,
        waiting_since: conversation.waiting_since.to_i,
        priority: nil,
        unread_count: 0
      }
    end

    it 'returns push event payload' do
      # the exceptions are the values that would be added in enterprise edition.
      expect(presenter.push_data.except(:applied_sla, :sla_events)).to include(expected_data)
    end

    context 'with a token session' do
      before do
        conversation.contact.assign_verified_attributes({ identifier: 'user-1' }, source: 'jwt')
        conversation.contact.save!
        conversation.contact_inbox.update!(verified_identifier: 'user-1')
      end

      it 'sends the computed verification answer and not the proven identifier' do
        payload = JSON.parse(presenter.push_data.to_json)

        expect(payload.dig('meta', 'hmac_verified')).to be(true)
        expect(payload['contact_inbox']).to include('id' => conversation.contact_inbox.id, 'hmac_verified' => true)
        expect(payload['contact_inbox']).not_to have_key('verified_identifier')
      end

      it 'sends one verification answer when the identifier changes before the queued job runs' do
        job_arguments = ActiveJob::Arguments.serialize([presenter.push_data])
        conversation.contact.update!(identifier: 'crm-9981')

        payload = JSON.parse(ActiveJob::Arguments.deserialize(job_arguments).first.to_json)

        expect(payload.dig('meta', 'hmac_verified')).to be(true)
        expect(payload.dig('contact_inbox', 'hmac_verified')).to be(true)
      end
    end

    it 'lists the users participating in the conversation' do
      agent = create(:user, account: conversation.account, role: :agent)
      create(:inbox_member, user: agent, inbox: conversation.inbox)
      create(:conversation_participant, conversation: conversation, account: conversation.account, user: agent)

      expect(presenter.push_data[:meta][:participant_ids]).to eq([agent.id])
    end
  end

  describe '#widget_data' do
    it 'returns only the conversation id and state' do
      expect(presenter.widget_data).to eq(
        id: conversation.display_id,
        inbox_id: conversation.inbox_id,
        contact_last_seen_at: conversation.contact_last_seen_at.to_i,
        status: conversation.status
      )
    end
  end

  describe '#webhook_data' do
    it 'reports the source id of the conversation contact inbox' do
      expect(presenter.webhook_data[:contact_inbox_source_ids]).to eq([conversation.contact_inbox.source_id])
    end

    context 'when the contact reaches the same inbox through several identities' do
      let(:whatsapp_channel) do
        create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
      end
      let(:contact_inbox) { create(:contact_inbox, inbox: whatsapp_channel.inbox, source_id: '2423423243') }
      let(:conversation) do
        create(:conversation, inbox: whatsapp_channel.inbox, contact_inbox: contact_inbox,
                              contact: contact_inbox.contact, account: whatsapp_channel.inbox.account)
      end

      it 'reports every source id the contact has in that inbox' do
        create(:contact_inbox, inbox: whatsapp_channel.inbox, contact: contact_inbox.contact, source_id: 'BR.2081978709342942')
        create(:contact_inbox, inbox: whatsapp_channel.inbox, contact: contact_inbox.contact, source_id: 'BR.ENT.9081726354')

        expect(presenter.webhook_data[:contact_inbox_source_ids])
          .to contain_exactly('2423423243', 'BR.2081978709342942', 'BR.ENT.9081726354')
      end

      it 'leaves out the identities the contact has in other inboxes' do
        other_channel = create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false,
                                                  account: whatsapp_channel.inbox.account)
        create(:contact_inbox, inbox: other_channel.inbox, contact: contact_inbox.contact, source_id: 'BR.7391028465738291')

        expect(presenter.webhook_data[:contact_inbox_source_ids]).to contain_exactly('2423423243')
      end
    end

    it 'includes account details for webhook consumers' do
      expect(presenter.webhook_data[:account]).to eq(conversation.account.webhook_data)
    end

    it 'normalizes hard-break backslashes in message content' do
      message = create(:message, conversation: conversation, account: conversation.account,
                                 message_type: :outgoing, content: "Hello\\\nWorld")
      data = presenter.webhook_data
      webhook_message = data[:messages].first

      expect(webhook_message).to be_present
      expect(webhook_message[:content]).to eq("Hello\nWorld")
      expect(webhook_message[:id]).to eq(message.id)
    end

    it 'preserves normal newlines in message content' do
      create(:message, conversation: conversation, account: conversation.account,
                       message_type: :outgoing, content: "Line one\n\nLine two")
      webhook_message = presenter.webhook_data[:messages].first

      expect(webhook_message[:content]).to eq("Line one\n\nLine two")
    end

    it 'returns empty messages when conversation has no chat messages' do
      expect(presenter.webhook_data[:messages]).to eq([])
    end
  end
end
