# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Inbox do
  let!(:inbox) { create(:inbox) }

  describe 'member_ids_with_assignment_capacity' do
    let!(:inbox_member_1) { create(:inbox_member, inbox: inbox) }
    let!(:inbox_member_2) { create(:inbox_member, inbox: inbox) }
    let!(:inbox_member_3) { create(:inbox_member, inbox: inbox) }
    let!(:inbox_member_4) { create(:inbox_member, inbox: inbox) }

    before do
      create(:conversation, inbox: inbox, assignee: inbox_member_1.user)
      # to test conversations in other inboxes won't impact
      create_list(:conversation, 3, assignee: inbox_member_1.user)
      create_list(:conversation, 2, inbox: inbox, account: inbox.account, assignee: inbox_member_2.user)
      create_list(:conversation, 3, inbox: inbox, account: inbox.account, assignee: inbox_member_3.user)
    end

    it 'validated max_assignment_limit' do
      account = create(:account)
      expect(build(:inbox, account: account, auto_assignment_config: { max_assignment_limit: 0 })).not_to be_valid
      expect(build(:inbox, account: account, auto_assignment_config: {})).to be_valid
      expect(build(:inbox, account: account, auto_assignment_config: { max_assignment_limit: 1 })).to be_valid
    end

    it 'returns member ids with assignment capacity with inbox max_assignment_limit is configured' do
      # agent 1 has 1 conversations, agent 2 has 2 conversations, agent 3 has 3 conversations and agent 4 with none
      inbox.update(auto_assignment_config: { max_assignment_limit: 2 })
      expect(inbox.member_ids_with_assignment_capacity).to contain_exactly(inbox_member_1.user_id, inbox_member_4.user_id)
    end

    it 'returns all member ids when inbox max_assignment_limit is not configured' do
      expect(inbox.member_ids_with_assignment_capacity).to match_array(inbox.members.ids)
    end
  end

  describe 'member_ids_with_assignment_capacity with V2 capacity' do
    let(:account) { create(:account) }
    let(:v2_inbox) { create(:inbox, account: account, enable_auto_assignment: true) }
    let(:agent_capacity_policy) { create(:agent_capacity_policy, account: account) }

    let!(:agent1) { create(:user, account: account, role: :agent, auto_offline: false) }
    let!(:agent2) { create(:user, account: account, role: :agent, auto_offline: false) }

    before do
      create(:inbox_member, inbox: v2_inbox, user: agent1)
      create(:inbox_member, inbox: v2_inbox, user: agent2)

      allow(OnlineStatusTracker).to receive(:get_available_users).and_return(
        agent1.id.to_s => 'online',
        agent2.id.to_s => 'online'
      )
    end

    context 'when assignment_v2 is enabled with capacity policies' do
      before do
        account.enable_features('assignment_v2', 'advanced_assignment')
        account.save!

        create(:inbox_capacity_limit, agent_capacity_policy: agent_capacity_policy, inbox: v2_inbox, conversation_limit: 1)
        agent1.account_users.find_by(account: account).update!(agent_capacity_policy: agent_capacity_policy)
        agent2.account_users.find_by(account: account).update!(agent_capacity_policy: agent_capacity_policy)
      end

      it 'filters out agents at capacity' do
        create(:conversation, inbox: v2_inbox, account: account, assignee: agent1, status: :open)

        result = v2_inbox.member_ids_with_assignment_capacity
        expect(result).to include(agent2.id)
        expect(result).not_to include(agent1.id)
      end

      it 'filters out all agents when all are at capacity' do
        create(:conversation, inbox: v2_inbox, account: account, assignee: agent1, status: :open)
        create(:conversation, inbox: v2_inbox, account: account, assignee: agent2, status: :open)

        expect(v2_inbox.member_ids_with_assignment_capacity).to be_empty
      end

      it 'skips V1 max_assignment_limit when V2 is enabled' do
        v2_inbox.update(auto_assignment_config: { max_assignment_limit: 100 })

        create(:conversation, inbox: v2_inbox, account: account, assignee: agent1, status: :open)

        result = v2_inbox.member_ids_with_assignment_capacity
        expect(result).not_to include(agent1.id)
      end
    end

    context 'when assignment_v2 is enabled without capacity policies' do
      before do
        account.enable_features('assignment_v2', 'advanced_assignment')
        account.save!
      end

      it 'returns all online agents' do
        result = v2_inbox.member_ids_with_assignment_capacity
        expect(result).to contain_exactly(agent1.id, agent2.id)
      end
    end

    context 'when advanced_assignment is disabled (downgraded account with stale policies)' do
      before do
        account.enable_features('assignment_v2')
        account.save!

        create(:inbox_capacity_limit, agent_capacity_policy: agent_capacity_policy, inbox: v2_inbox, conversation_limit: 1)
        agent1.account_users.find_by(account: account).update!(agent_capacity_policy: agent_capacity_policy)

        create(:conversation, inbox: v2_inbox, account: account, assignee: agent1, status: :open)
      end

      it 'does not enforce capacity limits' do
        result = v2_inbox.member_ids_with_assignment_capacity
        expect(result).to include(agent1.id)
      end
    end

    context 'when assignment_v2 is disabled (V1 path)' do
      before do
        v2_inbox.update(auto_assignment_config: { max_assignment_limit: 2 })
      end

      it 'uses V1 max_assignment_limit' do
        create_list(:conversation, 2, inbox: v2_inbox, account: account, assignee: agent1, status: :open)

        result = v2_inbox.member_ids_with_assignment_capacity
        expect(result).not_to include(agent1.id)
        expect(result).to include(agent2.id)
      end
    end
  end

  describe 'validations' do
    describe 'account inbox limit' do
      let(:account) { create(:account, limits: { inboxes: 1 }) }

      before do
        create(:inbox, account: account)
      end

      it 'prevents saving inboxes beyond the account limit' do
        new_inbox = build(:inbox, account: account)

        expect { new_inbox.save! }.to raise_error(CustomExceptions::Inbox::LimitExceeded, 'Account limit exceeded. Upgrade to a higher plan')
      end

      it 'serializes inbox creation per account before checking the limit' do
        other_account = create(:account)
        queries = []
        callback = ->(*, payload) { queries << payload[:sql] }

        ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') do
          build(:inbox, account: other_account).save!
        end

        expect(queries).to include("SELECT pg_advisory_xact_lock(#{Inbox::CREATE_LIMIT_LOCK_NAMESPACE}, #{other_account.id})")
      end

      it 'does not block updates to existing inboxes when the account is at the limit' do
        inbox = account.inboxes.first
        inbox.name = 'Updated Inbox'

        expect(inbox).to be_valid
      end
    end
  end

  describe 'bot provider exclusivity' do
    let(:account) { create(:account) }
    let(:inbox) { create(:inbox, account: account) }
    let(:agent_bot) { create(:agent_bot, account: account) }
    let(:assistant) { create(:captain_assistant, account: account) }

    context 'when an Agent Bot is connected' do
      let!(:connection) { create(:agent_bot_inbox, inbox: inbox, agent_bot: agent_bot) }

      it 'rejects Captain and Dialogflow' do
        captain_connection = build(:captain_inbox, inbox: inbox, captain_assistant: assistant)
        dialogflow_hook = build(:integrations_hook, :dialogflow, inbox: inbox, account: account)

        expect(captain_connection).not_to be_valid
        expect(captain_connection.errors[:base]).to include('Disconnect Agent Bot before connecting Captain')
        expect(dialogflow_hook).not_to be_valid
        expect(dialogflow_hook.errors[:base]).to include('Disconnect Agent Bot before connecting Dialogflow')
      end

      it 'allows Captain after the Agent Bot is disabled' do
        connection.inactive!

        expect(build(:captain_inbox, inbox: inbox, captain_assistant: assistant)).to be_valid
      end

      it 'ignores an Agent Bot connection whose bot was deleted' do
        agent_bot.destroy!

        expect(AgentBotInbox.exists?(inbox_id: inbox.id)).to be(true)
        expect(inbox.reload.external_bot_active?).to be(false)
        expect(build(:captain_inbox, inbox: inbox, captain_assistant: assistant)).to be_valid
      end
    end

    context 'when Captain is connected' do
      let!(:connection) { create(:captain_inbox, inbox: inbox, captain_assistant: assistant) }

      it 'rejects Agent Bot and Dialogflow' do
        agent_bot_connection = build(:agent_bot_inbox, inbox: inbox, agent_bot: agent_bot)
        dialogflow_hook = build(:integrations_hook, :dialogflow, inbox: inbox, account: account)

        expect(agent_bot_connection).not_to be_valid
        expect(agent_bot_connection.errors[:base]).to include('Disconnect Captain before connecting Agent Bot')
        expect(dialogflow_hook).not_to be_valid
        expect(dialogflow_hook.errors[:base]).to include('Disconnect Captain before connecting Dialogflow')
      end

      it 'allows Dialogflow after Captain is disconnected' do
        connection.destroy!

        expect(build(:integrations_hook, :dialogflow, inbox: inbox, account: account)).to be_valid
      end
    end

    context 'when Dialogflow is enabled' do
      let!(:hook) { create(:integrations_hook, :dialogflow, inbox: inbox, account: account) }

      it 'rejects Agent Bot and Captain' do
        agent_bot_connection = build(:agent_bot_inbox, inbox: inbox, agent_bot: agent_bot)
        captain_connection = build(:captain_inbox, inbox: inbox, captain_assistant: assistant)

        expect(agent_bot_connection).not_to be_valid
        expect(agent_bot_connection.errors[:base]).to include('Disconnect Dialogflow before connecting Agent Bot')
        expect(captain_connection).not_to be_valid
        expect(captain_connection.errors[:base]).to include('Disconnect Dialogflow before connecting Captain')
      end

      it 'allows Agent Bot after Dialogflow is disabled' do
        hook.disabled!

        expect(build(:agent_bot_inbox, inbox: inbox, agent_bot: agent_bot)).to be_valid
      end
    end

    it 'rejects enabling an inactive Agent Bot while Captain is connected' do
      connection = create(:agent_bot_inbox, inbox: inbox, agent_bot: agent_bot, status: :inactive)
      create(:captain_inbox, inbox: inbox, captain_assistant: assistant)

      expect { connection.active! }.to raise_error(ActiveRecord::RecordInvalid, /Disconnect Captain before connecting Agent Bot/)
    end

    it 'ignores a Captain connection whose assistant was deleted' do
      create(:captain_inbox, inbox: inbox, captain_assistant: assistant)
      assistant.destroy!

      expect(build(:agent_bot_inbox, inbox: inbox.reload, agent_bot: agent_bot)).to be_valid
    end

    it 'rejects enabling a disabled Dialogflow hook while Captain is connected' do
      hook = create(:integrations_hook, :dialogflow, inbox: inbox, account: account, status: :disabled)
      create(:captain_inbox, inbox: inbox, captain_assistant: assistant)

      expect { hook.enabled! }.to raise_error(ActiveRecord::RecordInvalid, /Disconnect Captain before connecting Dialogflow/)
    end

    it 'allows manual Agent Bot assignment on a Captain-connected inbox' do
      create(:captain_inbox, inbox: inbox, captain_assistant: assistant)
      conversation = create(:conversation, account: account, inbox: inbox).reload

      Conversations::AssignmentService.new(conversation: conversation, assignee_id: agent_bot.id, assignee_type: 'AgentBot').perform

      expect(conversation.reload.ai_assignee).to eq(agent_bot)
    end
  end

  describe 'audit log' do
    context 'when inbox is created' do
      it 'has associated audit log created' do
        expect(Audited::Audit.where(auditable_type: 'Inbox', action: 'create').count).to eq(1)
      end
    end

    context 'when inbox is updated' do
      it 'has associated audit log created' do
        inbox.update(name: 'Updated Inbox')
        expect(Audited::Audit.where(auditable_type: 'Inbox', action: 'update').count).to eq(1)
      end
    end

    context 'when channel is updated' do
      it 'has associated audit log created' do
        previous_color = inbox.channel.widget_color
        new_color = '#ff0000'
        inbox.channel.update(widget_color: new_color)

        # check if channel update creates an audit log against inbox
        expect(Audited::Audit.where(auditable_type: 'Inbox', action: 'update').count).to eq(1)
        # Check for the specific widget_color update in the audit log
        expect(Audited::Audit.where(auditable_type: 'Inbox', action: 'update',
                                    audited_changes: { 'widget_color' => [previous_color, new_color] }).count).to eq(1)
      end
    end

    context 'when channel hmac token is updated along with other attributes' do
      it 'does not include hmac token in the audit log' do
        inbox.channel.update(hmac_token: 'new-hmac-token', widget_color: '#00ff00')

        audit = Audited::Audit.where(auditable_type: 'Inbox', action: 'update').last
        expect(audit.audited_changes).to have_key('widget_color')
        expect(audit.audited_changes).not_to have_key('hmac_token')
      end
    end
  end

  describe 'audit log with api channel' do
    let!(:channel) { create(:channel_api) }
    let!(:inbox) { channel.inbox }

    context 'when inbox is created' do
      it 'has associated audit log created' do
        expect(Audited::Audit.where(auditable_type: 'Inbox', action: 'create').count).to eq(1)
      end
    end

    context 'when inbox is updated' do
      it 'has associated audit log created' do
        inbox.update(name: 'Updated Inbox')
        expect(Audited::Audit.where(auditable_type: 'Inbox', action: 'update').count).to eq(1)
      end
    end

    context 'when channel is updated' do
      it 'has associated audit log created' do
        previous_webhook = inbox.channel.webhook_url
        new_webhook = 'https://example2.com'
        inbox.channel.update(webhook_url: new_webhook)

        # check if channel update creates an audit log against inbox
        expect(Audited::Audit.where(auditable_type: 'Inbox', action: 'update').count).to eq(1)
        # Check for the specific webhook_update update in the audit log
        expect(Audited::Audit.where(auditable_type: 'Inbox', action: 'update',
                                    audited_changes: { 'webhook_url' => [previous_webhook, new_webhook] }).count).to eq(1)
      end
    end

    context 'when channel hmac token is rotated' do
      it 'has no associated audit log created' do
        inbox.channel.regenerate_hmac_token

        expect(Audited::Audit.where(auditable_type: 'Inbox', action: 'update').count).to eq(0)
      end
    end
  end

  describe 'audit log with whatsapp channel' do
    let(:channel) { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
    let(:inbox) { channel.inbox }

    before do
      stub_request(:get, 'https://graph.facebook.com/v14.0//message_templates?access_token=test_key')
        .with(
          headers: {
            'Accept' => '*/*',
            'Accept-Encoding' => 'gzip;q=1.0,deflate;q=0.6,identity;q=0.3',
            'User-Agent' => 'Ruby'
          }
        )
        .to_return(status: 200, body: '', headers: {})
    end

    context 'when inbox is created' do
      it 'has associated audit log created' do
        expect(Audited::Audit.where(auditable_type: 'Inbox', action: 'create').count).to eq(1)
      end
    end

    context 'when inbox is updated' do
      it 'has associated audit log created' do
        inbox.update(name: 'Updated Inbox')
        expect(Audited::Audit.where(auditable_type: 'Inbox', action: 'update').count).to eq(1)
      end
    end

    context 'when channel is updated' do
      it 'has associated audit log created' do
        previous_phone_number = inbox.channel.phone_number
        new_phone_number = '1234567890'
        inbox.channel.update(phone_number: new_phone_number)

        # check if channel update creates an audit log against inbox
        expect(Audited::Audit.where(auditable_type: 'Inbox', action: 'update').count).to eq(1)
        # Check for the specific phone_number update in the audit log
        expect(Audited::Audit.where(auditable_type: 'Inbox', action: 'update',
                                    audited_changes: { 'phone_number' => [previous_phone_number, new_phone_number] }).count).to eq(1)
      end
    end

    context 'when template sync runs' do
      it 'has no associated audit log created' do
        channel.sync_templates
        # check if template sync does not create an audit log
        expect(Audited::Audit.where(auditable_type: 'Inbox', action: 'update').count).to eq(0)
      end
    end

    context 'when a provider config call setting is toggled' do
      it 'audits only the allow-listed settings' do
        channel.update(provider_config: channel.provider_config.merge('recording_enabled' => false))

        audit = Audited::Audit.where(auditable_type: 'Inbox', action: 'update').last
        expect(audit.audited_changes['provider_config']).to eq([{}, { 'recording_enabled' => false }])
      end
    end

    context 'when only provider config credentials change' do
      it 'has no associated audit log created' do
        channel.update(provider_config: channel.provider_config.merge('api_key' => 'rotated_key'))

        expect(Audited::Audit.where(auditable_type: 'Inbox', action: 'update').count).to eq(0)
      end
    end

    context 'when provider config credentials and a call setting change together' do
      it 'audits only the call setting' do
        channel.update(provider_config: channel.provider_config.merge('api_key' => 'rotated_key', 'calling_enabled' => true))

        audit = Audited::Audit.where(auditable_type: 'Inbox', action: 'update').last
        expect(audit.audited_changes['provider_config']).to eq([{}, { 'calling_enabled' => true }])
      end
    end

    context 'when an allow-listed provider config key holds a non boolean value' do
      it 'has no associated audit log created' do
        channel.update(provider_config: channel.provider_config.merge('recording_enabled' => { 'x' => 'secret' }))

        expect(Audited::Audit.where(auditable_type: 'Inbox', action: 'update').count).to eq(0)
      end
    end

    context 'when provider config is set for the first time' do
      it 'audits the call settings present after the change' do
        channel.update_column(:provider_config, nil) # rubocop:disable Rails/SkipsModelValidations
        channel.update(provider_config: { 'calling_enabled' => true, 'api_key' => 'test_key' })

        audit = Audited::Audit.where(auditable_type: 'Inbox', action: 'update').last
        expect(audit.audited_changes['provider_config']).to eq([{}, { 'calling_enabled' => true }])
      end
    end
  end

  describe 'audit log with email channel' do
    let!(:channel) { create(:channel_email, :imap_email) }

    context 'when channel provider config is updated' do
      it 'does not include provider config in the audit log' do
        channel.update(imap_address: 'imap.updated.com', provider_config: { access_token: 'super-secret-token' })

        audit = Audited::Audit.where(auditable_type: 'Inbox', action: 'update').last
        expect(audit.audited_changes).to have_key('imap_address')
        expect(audit.audited_changes).not_to have_key('provider_config')
      end
    end

    context 'when channel passwords are updated' do
      it 'does not include credential attributes in the audit log' do
        channel.update(imap_login: 'updated@example.com', imap_password: 'new-imap-password', smtp_password: 'new-smtp-password')

        audit = Audited::Audit.where(auditable_type: 'Inbox', action: 'update').last
        expect(audit.audited_changes).to have_key('imap_login')
        expect(audit.audited_changes.keys).not_to include('imap_password', 'smtp_password')
      end
    end
  end

  describe 'audit log with telegram channel' do
    let!(:channel) { create(:channel_telegram) }

    context 'when channel bot token is updated' do
      it 'does not include credential attributes in the audit log' do
        channel.update(bot_token: 'updated-bot-token')

        expect(Audited::Audit.where(auditable_type: 'Inbox', action: 'update').count).to eq(0)
      end
    end
  end

  describe '#closed_for_calls?' do
    let(:account) { create(:account) }
    let(:twilio_inbox) do
      allow(Twilio::VoiceWebhookSetupService).to receive(:new)
        .and_return(instance_double(Twilio::VoiceWebhookSetupService, perform: "AP#{SecureRandom.hex(8)}"))
      create(:channel_twilio_sms, :with_voice, account: account).inbox
    end
    let(:whatsapp_inbox) { create(:channel_whatsapp, account: account, sync_templates: false, validate_provider_config: false).inbox }

    def configure(calls_inbox, business_hours_calls:, working_hours:, open_now:)
      calls_inbox.channel.provider_config = calls_inbox.channel.provider_config.merge('business_hours_calls_enabled' => business_hours_calls)
      calls_inbox.channel.save!(validate: false)
      calls_inbox.update!(working_hours_enabled: working_hours)
      calls_inbox.working_hours.each { |hours| hours.update!(closed_all_day: !open_now, open_all_day: open_now) }
    end

    it 'is closed for calls only outside the hours of an inbox that applies them to calls, on both providers' do
      [twilio_inbox, whatsapp_inbox].each do |calls_inbox|
        configure(calls_inbox, business_hours_calls: true, working_hours: true, open_now: false)
        expect(calls_inbox.reload.closed_for_calls?).to be true

        configure(calls_inbox, business_hours_calls: true, working_hours: true, open_now: true)
        expect(calls_inbox.reload.closed_for_calls?).to be false

        configure(calls_inbox, business_hours_calls: false, working_hours: true, open_now: false)
        expect(calls_inbox.reload.closed_for_calls?).to be false
      end
    end

    it 'rings as usual when the inbox has business hours turned off, even if calls follow them' do
      [twilio_inbox, whatsapp_inbox].each do |calls_inbox|
        configure(calls_inbox, business_hours_calls: true, working_hours: false, open_now: false)
        expect(calls_inbox.reload.closed_for_calls?).to be false
      end
    end

    it 'holds off auto-assignment for the calls of Twilio and WhatsApp inboxes only' do
      expect([twilio_inbox, whatsapp_inbox].map(&:rings_for_calls?)).to eq([true, true])
      expect(inbox.rings_for_calls?).to be false
    end
  end
end
