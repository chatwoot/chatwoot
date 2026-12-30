require 'rails_helper'

describe Notification::PushNotificationService do
  let!(:account) { create(:account) }
  let!(:user) { create(:user, account: account) }
  let!(:notification) { create(:notification, user: user, account: user.accounts.first) }
  let(:fcm_double) { instance_double(FCM) }
  let(:fcm_service_double) { instance_double(Notification::FcmService, fcm_client: fcm_double) }

  describe '#perform' do
    context 'when the push server returns success' do
      before do
        allow(WebPush).to receive(:payload_send).and_return(true)
        allow(Rails.logger).to receive(:info)
        allow(Notification::FcmService).to receive(:new).and_return(fcm_service_double)
        allow(fcm_double).to receive(:send_v1).and_return({ body: { 'results': [] }.to_json })
        allow(GlobalConfigService).to receive(:load).with('FIREBASE_PROJECT_ID', nil).and_return('test_project_id')
        allow(GlobalConfigService).to receive(:load).with('FIREBASE_CREDENTIALS', nil).and_return('test_credentials')
      end

      it 'sends webpush notifications for webpush subscription' do
        with_modified_env VAPID_PUBLIC_KEY: 'test' do
          create(:notification_subscription, user: notification.user)

          described_class.new(notification: notification).perform
          expect(WebPush).to have_received(:payload_send)
          expect(Notification::FcmService).not_to have_received(:new)
          expect(Rails.logger).to have_received(:info).with("Browser push sent to #{user.email} with title #{notification.push_message_title}")
        end
      end

      it 'skips and removes a webpush subscription with an unsupported endpoint' do
        with_modified_env VAPID_PUBLIC_KEY: 'test' do
          subscription = create(:notification_subscription, user: notification.user)
          subscription.update_columns(subscription_attributes: { endpoint: 'https://example.com/push', auth: 'test' }) # rubocop:disable Rails/SkipsModelValidations

          described_class.new(notification: notification).perform
          expect(WebPush).not_to have_received(:payload_send)
          expect(NotificationSubscription.exists?(subscription.id)).to be(false)
        end
      end

      it 'sends a fcm notification for firebase subscription' do
        with_modified_env ENABLE_PUSH_RELAY_SERVER: 'false' do
          create(:notification_subscription, user: notification.user, subscription_type: 'fcm')

          described_class.new(notification: notification).perform
          expect(Notification::FcmService).to have_received(:new)
          expect(fcm_double).to have_received(:send_v1)
          expect(WebPush).not_to have_received(:payload_send)
          expect(Rails.logger).to have_received(:info).with("FCM push sent to #{user.email} with title #{notification.push_message_title}")
        end
      end

      context 'with an Android subscription that supports conversation cards' do
        let(:conversation) { notification.primary_actor }
        let(:message) { create(:message, conversation: conversation, account: account, inbox: conversation.inbox, content: 'Hello there') }

        before do
          notification.update!(notification_type: :assigned_conversation_new_message, secondary_actor: message)
          notification.user.notification_settings.find_by!(account: account).update!(push_assigned_conversation_new_message: true)
          create(
            :notification_subscription, user: notification.user, subscription_type: 'fcm',
            subscription_attributes: { push_token: 'test-push-token', devicePlatform: 'Android', android_conversation_cards: 'v1' }
          )
        end

        it 'sends the message and conversation IDs in a data-only payload when enabled' do
          with_modified_env CHATWOOT_ANDROID_CONVERSATION_CARDS: '1', ENABLE_PUSH_RELAY_SERVER: 'false' do
            described_class.new(notification: notification).perform

            expect(fcm_double).to have_received(:send_v1).with(
              token: 'test-push-token', android: { priority: 'high' },
              data: hash_including(cw_card: 'v1', cw_account: account.id.to_s, cw_recipient: user.id.to_s,
                                   cw_conversation: conversation.display_id.to_s, cw_message: message.id.to_s)
            )
          end
        end

        it 'keeps the legacy display payload when disabled' do
          with_modified_env CHATWOOT_ANDROID_CONVERSATION_CARDS: '0', ENABLE_PUSH_RELAY_SERVER: 'false' do
            described_class.new(notification: notification).perform

            expect(fcm_double).to have_received(:send_v1).with(hash_including(:notification, :apns))
          end
        end
      end
    end
  end

  context 'when the push server returns error' do
    it 'sends webpush notifications for webpush subscription' do
      with_modified_env VAPID_PUBLIC_KEY: 'test' do
        mock_response = instance_double(Net::HTTPResponse, body: 'Subscription is invalid')
        mock_host = 'fcm.googleapis.com'

        allow(WebPush).to receive(:payload_send).and_raise(WebPush::InvalidSubscription.new(mock_response, mock_host))
        allow(Rails.logger).to receive(:info)

        create(:notification_subscription, :browser_push, user: notification.user)

        expect(Rails.logger).to receive(:info) do |message|
          expect(message).to include('WebPush subscription expired:')
        end

        described_class.new(notification: notification).perform
      end
    end
  end
end
