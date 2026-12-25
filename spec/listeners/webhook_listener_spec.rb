require 'rails_helper'
describe WebhookListener do
  let(:listener) { described_class.instance }
  let!(:account) { create(:account) }
  let(:report_identity) { Reports::UpdateAccountIdentity.new(account, Time.zone.now) }
  let!(:user) { create(:user, account: account) }
  let!(:inbox) { create(:inbox, account: account) }
  let!(:contact) { create(:contact, account: account) }
  let!(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: user) }
  let!(:message) do
    create(:message, message_type: 'outgoing',
                     account: account, inbox: inbox, conversation: conversation)
  end
  let!(:message_created_event) { Events::Base.new(event_name, Time.zone.now, message: message) }
  let!(:conversation_created_event) { Events::Base.new(event_name, Time.zone.now, conversation: conversation) }
  let!(:contact_event) { Events::Base.new(event_name, Time.zone.now, contact: contact) }

  describe '#message_created' do
    let(:event_name) { :'message.created' }

    context 'when webhook is not configured' do
      it 'does not trigger webhook' do
        expect(WebhookJob).to receive(:perform_later).exactly(0).times
        listener.message_created(message_created_event)
      end
    end

    context 'when webhook is configured and event is subscribed' do
      it 'triggers the webhook event' do
        webhook = create(:webhook, inbox: inbox, account: account)
        expect(WebhookJob).to receive(:perform_later).with(
          webhook.url, message.webhook_data.merge(event: 'message_created'), :account_webhook,
          secret: webhook.secret, delivery_id: instance_of(String)
        ).once
        listener.message_created(message_created_event)
      end
    end

    context 'when webhook is configured and event is not subscribed' do
      it 'does not trigger the webhook event' do
        create(:webhook, subscriptions: ['conversation_created'], inbox: inbox, account: account)
        expect(WebhookJob).not_to receive(:perform_later)
        listener.message_created(message_created_event)
      end
    end

    context 'when API and webhook access is disabled for the account' do
      before do
        allow(account).to receive(:api_and_webhooks_enabled?).and_return(false)
        allow(message).to receive(:inbox).and_return(inbox)
        allow(inbox).to receive(:account).and_return(account)
      end

      it 'does not trigger account webhooks' do
        create(:webhook, inbox: inbox, account: account)
        expect(WebhookJob).not_to receive(:perform_later)
        listener.message_created(message_created_event)
      end

      it 'still triggers API inbox webhooks' do
        channel_api = create(:channel_api, account: account)
        api_inbox = channel_api.inbox
        api_conversation = create(:conversation, account: account, inbox: api_inbox, assignee: user)
        api_message = create(:message, message_type: 'outgoing', account: account, inbox: api_inbox, conversation: api_conversation)
        api_event = Events::Base.new(event_name, Time.zone.now, message: api_message)
        allow(api_message).to receive(:inbox).and_return(api_inbox)
        allow(api_inbox).to receive(:account).and_return(account)
        expect(WebhookJob).to receive(:perform_later).with(
          channel_api.webhook_url, api_message.webhook_data.merge(event: 'message_created'),
          :api_inbox_webhook, secret: channel_api.secret, delivery_id: instance_of(String)
        ).once
        listener.message_created(api_event)
      end
    end

    context 'when api_and_webhooks feature is disabled on self-hosted' do
      it 'still triggers account webhooks' do
        allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(false)
        account.disable_features!('api_and_webhooks')
        webhook = create(:webhook, inbox: inbox, account: account)

        expect(WebhookJob).to receive(:perform_later).with(
          webhook.url, message.webhook_data.merge(event: 'message_created'), :account_webhook,
          secret: webhook.secret, delivery_id: instance_of(String)
        ).once

        listener.message_created(message_created_event)
      end
    end

    context 'when inbox is an API Channel' do
      it 'triggers webhook if webhook_url is present' do
        channel_api = create(:channel_api, account: account)
        api_inbox = channel_api.inbox
        api_conversation = create(:conversation, account: account, inbox: api_inbox, assignee: user)
        api_message = create(
          :message,
          message_type: 'outgoing',
          account: account,
          inbox: api_inbox,
          conversation: api_conversation
        )
        api_event = Events::Base.new(event_name, Time.zone.now, message: api_message)
        expect(WebhookJob).to receive(:perform_later).with(
          channel_api.webhook_url, api_message.webhook_data.merge(event: 'message_created'),
          :api_inbox_webhook, secret: channel_api.secret, delivery_id: instance_of(String)
        ).once
        listener.message_created(api_event)
      end

      it 'does not trigger webhook if webhook_url is not present' do
        channel_api = create(:channel_api, webhook_url: nil, account: account)
        api_inbox = channel_api.inbox
        api_conversation = create(:conversation, account: account, inbox: api_inbox, assignee: user)
        api_message = create(
          :message,
          message_type: 'outgoing',
          account: account,
          inbox: channel_api.inbox,
          conversation: api_conversation
        )
        api_event = Events::Base.new(event_name, Time.zone.now, message: api_message)
        expect(WebhookJob).not_to receive(:perform_later)
        listener.message_created(api_event)
      end
    end
  end

  describe '#message_updated' do
    let(:event_name) { :'message.updated' }
    let!(:message_updated_event) { Events::Base.new(event_name, Time.zone.now, message: message) }

    context 'when webhook is configured and event is subscribed' do
      it 'includes the updated message status when a newer message exists' do
        webhook = create(:webhook, subscriptions: ['message_updated'], inbox: inbox, account: account)
        newer_message = create(:message, account: account, inbox: inbox, conversation: conversation)
        message.update!(status: :delivered)

        expect(WebhookJob).to receive(:perform_later).with(
          webhook.url,
          hash_including(
            event: 'message_updated', id: message.id, status: 'delivered',
            conversation: hash_including(messages: [hash_including(id: newer_message.id, status: 'sent')])
          ),
          :account_webhook,
          secret: webhook.secret, delivery_id: instance_of(String)
        ).once

        listener.message_updated(message_updated_event)
      end
    end

    context 'when webhook is configured' do
      it 'triggers the webhook event when message content or status updates' do
        webhook = create(:webhook, inbox: inbox, account: account)
        event = Events::Base.new(
          event_name,
          Time.zone.now,
          message: message,
          previous_changes: { 'content' => %w[old new], 'updated_at' => [Time.zone.now, Time.zone.now] }
        )
        expect(WebhookJob).to receive(:perform_later).with(
          webhook.url, message.webhook_data.merge(event: 'message_updated'), :account_webhook,
          secret: webhook.secret, delivery_id: instance_of(String)
        ).once
        listener.message_updated(event)
      end

      it 'triggers account webhook event when only external_error changes' do
        webhook = create(:webhook, inbox: inbox, account: account)
        event = Events::Base.new(
          event_name,
          Time.zone.now,
          message: message,
          previous_changes: {
            'content_attributes' => [
              { 'external_error' => '502 Bad Gateway' },
              { 'external_error' => '504 Gateway Timeout' }
            ],
            'updated_at' => [Time.zone.now, Time.zone.now]
          }
        )
        expect(WebhookJob).to receive(:perform_later).with(
          webhook.url, message.webhook_data.merge(event: 'message_updated'), :account_webhook,
          secret: webhook.secret, delivery_id: instance_of(String)
        )
        listener.message_updated(event)
      end

      it 'triggers webhook event when other content_attributes change' do
        create(:webhook, inbox: inbox, account: account)
        event = Events::Base.new(
          event_name,
          Time.zone.now,
          message: message,
          previous_changes: {
            'content_attributes' => [
              { 'external_error' => '502 Bad Gateway', 'translations' => nil },
              { 'external_error' => '502 Bad Gateway', 'translations' => { 'en' => 'hello' } }
            ],
            'updated_at' => [Time.zone.now, Time.zone.now]
          }
        )
        expect(WebhookJob).to receive(:perform_later).once
        listener.message_updated(event)
      end
    end

    context 'when inbox is an API Channel' do
      it 'does not trigger webhook when only external_error changes' do
        channel_api = create(:channel_api, account: account)
        api_inbox = channel_api.inbox
        api_conversation = create(:conversation, account: account, inbox: api_inbox, assignee: user)
        api_message = create(:message, message_type: 'outgoing', account: account, inbox: api_inbox, conversation: api_conversation)
        api_event = Events::Base.new(
          event_name,
          Time.zone.now,
          message: api_message,
          previous_changes: {
            'content_attributes' => [
              { 'external_error' => '502 Bad Gateway' },
              { 'external_error' => '504 Gateway Timeout' }
            ],
            'updated_at' => [Time.zone.now, Time.zone.now]
          }
        )

        expect(WebhookJob).not_to receive(:perform_later)
        listener.message_updated(api_event)
      end
    end
  end

  describe '#conversation_created' do
    let(:event_name) { :'conversation.created' }

    context 'when webhook is not configured' do
      it 'does not trigger webhook' do
        expect(WebhookJob).to receive(:perform_later).exactly(0).times
        listener.conversation_created(conversation_created_event)
      end
    end

    context 'when webhook is configured' do
      it 'triggers webhook' do
        webhook = create(:webhook, inbox: inbox, account: account)
        expect(WebhookJob).to receive(:perform_later).with(
          webhook.url, conversation.webhook_data.merge(event: 'conversation_created'), :account_webhook,
          secret: webhook.secret, delivery_id: instance_of(String)
        ).once
        listener.conversation_created(conversation_created_event)
      end

      it 'includes account details in the conversation payload' do
        webhook = create(:webhook, inbox: inbox, account: account)
        expect(WebhookJob).to receive(:perform_later).with(
          webhook.url,
          hash_including(account: account.webhook_data),
          :account_webhook,
          hash_including(secret: webhook.secret)
        ).once
        listener.conversation_created(conversation_created_event)
      end
    end

    context 'when inbox is an API Channel' do
      it 'triggers webhook if webhook_url is present' do
        channel_api = create(:channel_api, account: account)
        api_inbox = channel_api.inbox
        api_conversation = create(:conversation, account: account, inbox: api_inbox, assignee: user)
        api_event = Events::Base.new(event_name, Time.zone.now, conversation: api_conversation)
        expect(WebhookJob).to receive(:perform_later).with(
          channel_api.webhook_url,
          api_conversation.webhook_data.merge(event: 'conversation_created'),
          :api_inbox_webhook, secret: channel_api.secret, delivery_id: instance_of(String)
        ).once
        listener.conversation_created(api_event)
      end

      it 'does not trigger webhook if webhook_url is not present' do
        channel_api = create(:channel_api, webhook_url: nil, account: account)
        api_inbox = channel_api.inbox
        api_conversation = create(:conversation, account: account, inbox: api_inbox, assignee: user)
        api_event = Events::Base.new(event_name, Time.zone.now, conversation: api_conversation)
        expect(WebhookJob).not_to receive(:perform_later)
        listener.conversation_created(api_event)
      end
    end
  end

  describe '#conversation_updated' do
    let(:custom_attributes) { { test: nil } }
    let!(:conversation_updated_event) do
      Events::Base.new(
        event_name, Time.zone.now,
        conversation: conversation.reload,
        changed_attributes: {
          custom_attributes: [{ test: nil }, { test: 'testing custom attri webhook' }]
        }
      )
    end
    let(:event_name) { :'conversation.updated' }

    context 'when webhook is not configured' do
      it 'does not trigger webhook' do
        expect(WebhookJob).to receive(:perform_later).exactly(0).times
        listener.conversation_updated(conversation_updated_event)
      end
    end

    context 'when webhook is configured' do
      it 'triggers webhook' do
        webhook = create(:webhook, inbox: inbox, account: account)

        conversation.update(custom_attributes: { test: 'testing custom attri webhook' })

        expect(WebhookJob).to receive(:perform_later).with(
          webhook.url,
          conversation.webhook_data.merge(
            event: 'conversation_updated',
            changed_attributes: [
              {
                custom_attributes: {
                  previous_value: { test: nil },
                  current_value: { test: 'testing custom attri webhook' }
                }
              }
            ]
          ),
          :account_webhook,
          secret: webhook.secret, delivery_id: instance_of(String)
        ).once

        listener.conversation_updated(conversation_updated_event)
      end
    end
  end

  describe '#contact_created' do
    let(:event_name) { :'contact.created' }

    context 'when webhook is not configured' do
      it 'does not trigger webhook' do
        expect(WebhookJob).to receive(:perform_later).exactly(0).times
        listener.contact_created(contact_event)
      end
    end

    context 'when webhook is configured' do
      it 'triggers webhook' do
        webhook = create(:webhook, account: account)
        expect(WebhookJob).to receive(:perform_later).with(
          webhook.url, contact.webhook_data.merge(event: 'contact_created'), :account_webhook,
          secret: webhook.secret, delivery_id: instance_of(String)
        ).once
        listener.contact_created(contact_event)
      end
    end
  end

  describe '#contact_updated' do
    let(:event_name) { :'contact.updated' }
    let!(:contact_updated_event) { Events::Base.new(event_name, Time.zone.now, contact: contact, changed_attributes: changed_attributes) }
    let(:changed_attributes) { { 'name' => ['Jane', 'Jane Doe'] } }

    context 'when webhook is not configured' do
      it 'does not trigger webhook' do
        expect(WebhookJob).to receive(:perform_later).exactly(0).times
        listener.contact_updated(contact_updated_event)
      end
    end

    context 'when webhook is configured and there is no changed attributes' do
      let(:changed_attributes) { {} }

      it 'triggers webhook' do
        create(:webhook, account: account)
        expect(WebhookJob).to receive(:perform_later).exactly(0).times
        listener.contact_updated(contact_updated_event)
      end
    end

    context 'when webhook is configured and there are changed attributes' do
      it 'triggers webhook' do
        webhook = create(:webhook, account: account)
        expect(WebhookJob).to receive(:perform_later).with(
          webhook.url,
          contact.webhook_data.merge(
            event: 'contact_updated',
            changed_attributes: [{ 'name' => { :current_value => 'Jane Doe', :previous_value => 'Jane' } }]
          ),
          :account_webhook,
          secret: webhook.secret, delivery_id: instance_of(String)
        ).once
        listener.contact_updated(contact_updated_event)
      end
    end
  end

  describe '#inbox_created' do
    let(:event_name) { :'inbox.created' }
    let!(:inbox_created_event) { Events::Base.new(event_name, Time.zone.now, inbox: inbox) }

    context 'when webhook is not configured' do
      it 'does not trigger webhook' do
        expect(WebhookJob).to receive(:perform_later).exactly(0).times
        listener.inbox_created(inbox_created_event)
      end
    end

    context 'when webhook is configured' do
      it 'triggers webhook' do
        inbox_data = Inbox::EventDataPresenter.new(inbox).webhook_data
        webhook = create(:webhook, account: account, subscriptions: ['inbox_created'])
        expect(WebhookJob).to receive(:perform_later).with(
          webhook.url, inbox_data.merge(event: 'inbox_created'), :account_webhook,
          secret: webhook.secret, delivery_id: instance_of(String)
        ).once
        listener.inbox_created(inbox_created_event)
      end

      it 'includes account details in the inbox payload' do
        webhook = create(:webhook, account: account, subscriptions: ['inbox_created'])
        expect(WebhookJob).to receive(:perform_later).with(
          webhook.url,
          hash_including(account: account.webhook_data),
          :account_webhook,
          hash_including(secret: webhook.secret)
        ).once
        listener.inbox_created(inbox_created_event)
      end
    end
  end

  describe '#inbox_updated' do
    let(:event_name) { :'inbox.updated' }
    let!(:inbox_updated_event) { Events::Base.new(event_name, Time.zone.now, inbox: inbox, changed_attributes: changed_attributes) }
    let(:changed_attributes) { {} }

    context 'when webhook is not configured' do
      it 'does not trigger webhook' do
        expect(WebhookJob).to receive(:perform_later).exactly(0).times
        listener.inbox_updated(inbox_updated_event)
      end
    end

    context 'when webhook is configured and there are no changed attributes' do
      it 'triggers webhook' do
        create(:webhook, account: account, subscriptions: ['inbox_updated'])
        expect(WebhookJob).to receive(:perform_later).exactly(0).times
        listener.inbox_updated(inbox_updated_event)
      end
    end

    context 'when webhook is configured' do
      let(:changed_attributes) { { 'name' => ['Inbox 1', inbox.name] } }

      it 'triggers webhook' do
        webhook = create(:webhook, account: account, subscriptions: ['inbox_updated'])

        inbox_data = Inbox::EventDataPresenter.new(inbox).webhook_data
        changed_attributes_data = [{ 'name' => { 'previous_value': 'Inbox 1', 'current_value': inbox.name } }]

        expect(WebhookJob).to receive(:perform_later).with(
          webhook.url,
          inbox_data.merge(event: 'inbox_updated', changed_attributes: changed_attributes_data),
          :account_webhook,
          secret: webhook.secret, delivery_id: instance_of(String)
        ).once

        listener.inbox_updated(inbox_updated_event)
      end
    end
  end

  describe '#article_created' do
    let(:event_name) { :'article.created' }
    let(:article) { create(:article, account: account, portal: create(:portal, account: account), author: user) }
    let!(:article_created_event) { Events::Base.new(event_name, Time.zone.now, article: article) }

    context 'when webhook is not configured' do
      it 'does not trigger webhook' do
        expect(WebhookJob).to receive(:perform_later).exactly(0).times
        listener.article_created(article_created_event)
      end
    end

    context 'when webhook is configured' do
      it 'triggers webhook' do
        webhook = create(:webhook, account: account, subscriptions: ['article_created'])
        expect(WebhookJob).to receive(:perform_later).with(
          webhook.url, article.webhook_data.merge(event: 'article_created'), :account_webhook,
          secret: webhook.secret, delivery_id: instance_of(String)
        ).once
        listener.article_created(article_created_event)
      end
    end
  end

  describe '#article_updated' do
    let(:event_name) { :'article.updated' }
    let(:article) { create(:article, account: account, portal: create(:portal, account: account), author: user) }
    let!(:article_updated_event) do
      Events::Base.new(event_name, Time.zone.now, article: article, changed_attributes: { 'title' => ['Refund policy', article.title] })
    end

    context 'when webhook is not configured' do
      it 'does not trigger webhook' do
        expect(WebhookJob).to receive(:perform_later).exactly(0).times
        listener.article_updated(article_updated_event)
      end
    end

    context 'when webhook is configured and there are no changed attributes' do
      it 'does not trigger webhook' do
        create(:webhook, account: account, subscriptions: ['article_updated'])
        unchanged_event = Events::Base.new(event_name, Time.zone.now, article: article, changed_attributes: {})

        expect(WebhookJob).to receive(:perform_later).exactly(0).times
        listener.article_updated(unchanged_event)
      end
    end

    context 'when webhook is configured and there are changed attributes' do
      it 'triggers webhook' do
        webhook = create(:webhook, account: account, subscriptions: ['article_updated'])
        changed_attributes_data = [{ 'title' => { previous_value: 'Refund policy', current_value: article.title } }]

        expect(WebhookJob).to receive(:perform_later).with(
          webhook.url,
          article.webhook_data.merge(event: 'article_updated', changed_attributes: changed_attributes_data),
          :account_webhook,
          secret: webhook.secret, delivery_id: instance_of(String)
        ).once
        listener.article_updated(article_updated_event)
      end
    end
  end

  describe '#article_deleted' do
    let(:event_name) { :'article.deleted' }
    let(:article) { create(:article, account: account, portal: create(:portal, account: account), author: user) }
    let!(:article_deleted_event) { Events::Base.new(event_name, Time.zone.now, article_data: article.webhook_data) }

    context 'when webhook is not configured' do
      it 'does not trigger webhook' do
        expect(WebhookJob).to receive(:perform_later).exactly(0).times
        listener.article_deleted(article_deleted_event)
      end
    end

    context 'when webhook is configured' do
      it 'triggers webhook' do
        webhook = create(:webhook, account: account, subscriptions: ['article_deleted'])
        expect(WebhookJob).to receive(:perform_later).with(
          webhook.url, article.webhook_data.merge(event: 'article_deleted'), :account_webhook,
          secret: webhook.secret, delivery_id: instance_of(String)
        ).once
        listener.article_deleted(article_deleted_event)
      end
    end
  end

  describe '#conversation_typing_on' do
    let(:event_name) { :'conversation.typing_on' }
    let!(:typing_event) { Events::Base.new(event_name, Time.zone.now, conversation: conversation, user: user) }

    context 'when webhook is not configured' do
      it 'does not trigger webhook' do
        expect(WebhookJob).not_to receive(:perform_later)
        listener.conversation_typing_on(typing_event)
      end
    end

    context 'when webhook is configured' do
      it 'triggers webhook' do
        webhook = create(:webhook, inbox: inbox, account: account, subscriptions: ['conversation_typing_on'])

        payload = {
          event: 'conversation_typing_on',
          user: user.webhook_data,
          conversation: conversation.webhook_data,
          is_private: false
        }

        expect(WebhookJob).to receive(:perform_later).with(
          webhook.url, payload, :account_webhook,
          secret: webhook.secret, delivery_id: instance_of(String)
        ).once
        listener.conversation_typing_on(typing_event)
      end
    end

    context 'when inbox is an API Channel' do
      it 'triggers webhook if webhook_url is present' do
        channel_api = create(:channel_api, account: account)
        api_inbox = channel_api.inbox
        api_conversation = create(:conversation, account: account, inbox: api_inbox, assignee: user)
        api_event = Events::Base.new(event_name, Time.zone.now, conversation: api_conversation, user: user, is_private: false)

        payload = {
          event: 'conversation_typing_on',
          user: user.webhook_data,
          conversation: api_conversation.webhook_data,
          is_private: false
        }

        expect(WebhookJob).to receive(:perform_later).with(
          channel_api.webhook_url, payload, :api_inbox_webhook,
          secret: channel_api.secret, delivery_id: instance_of(String)
        ).once
        listener.conversation_typing_on(api_event)
      end
    end
  end

  describe '#conversation_typing_off' do
    let(:event_name) { :'conversation.typing_off' }
    let!(:typing_event) { Events::Base.new(event_name, Time.zone.now, conversation: conversation, user: user, is_private: false) }

    context 'when webhook is not configured' do
      it 'does not trigger webhook' do
        expect(WebhookJob).not_to receive(:perform_later)
        listener.conversation_typing_off(typing_event)
      end
    end

    context 'when webhook is configured' do
      it 'triggers webhook' do
        webhook = create(:webhook, inbox: inbox, account: account, subscriptions: ['conversation_typing_off'])

        payload = {
          event: 'conversation_typing_off',
          user: user.webhook_data,
          conversation: conversation.webhook_data,
          is_private: false
        }

        expect(WebhookJob).to receive(:perform_later).with(
          webhook.url, payload, :account_webhook,
          secret: webhook.secret, delivery_id: instance_of(String)
        ).once
        listener.conversation_typing_off(typing_event)
      end
    end
  end
end
