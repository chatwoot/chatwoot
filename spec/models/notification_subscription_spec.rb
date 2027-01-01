# frozen_string_literal: true

require 'rails_helper'

RSpec.describe NotificationSubscription do
  describe 'browser push endpoint validation' do
    let(:user) { create(:user) }

    def build_browser_push(endpoint)
      build(:notification_subscription, user: user, identifier: endpoint.to_s, subscription_attributes: { endpoint: endpoint, auth: 'a' })
    end

    [
      'https://fcm.googleapis.com/fcm/send/abc',
      'https://jmt17.google.com/fcm/send/abc',
      'https://updates.push.services.mozilla.com/wpush/v2/abc',
      'https://wns2-bn3p.notify.windows.com/w/?token=abc',
      'https://web.push.apple.com/abc',
      'https://api.push.apple.com/abc'
    ].each do |endpoint|
      it "accepts #{URI.parse(endpoint).host}" do
        expect(build_browser_push(endpoint)).to be_valid
      end
    end

    [
      'http://fcm.googleapis.com/fcm/send/abc',
      'https://example.com/push',
      'https://fcm.googleapis.com.example.com/push',
      'https://notify.windows.com.example.com/push',
      'https://10.0.0.1/push',
      'https://localhost:8443/push',
      'not a url',
      nil
    ].each do |endpoint|
      it "rejects #{endpoint.inspect}" do
        subscription = build_browser_push(endpoint)

        expect(subscription).not_to be_valid
        expect(subscription.errors[:subscription_attributes]).to be_present
      end
    end

    it 'does not validate endpoints for fcm subscriptions' do
      subscription = build(:notification_subscription, :fcm, user: user, subscription_attributes: { push_token: 'token', device_id: 'device' })

      expect(subscription).to be_valid
    end
  end
end
