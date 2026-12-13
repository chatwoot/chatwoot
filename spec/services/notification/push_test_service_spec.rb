require 'rails_helper'

describe Notification::PushTestService do
  let(:user) { create(:user) }

  before { allow(WebPush).to receive(:payload_send).and_return(true) }

  it 'sends a test push to a supported browser push endpoint' do
    subscription = create(:notification_subscription, user: user)

    with_modified_env VAPID_PUBLIC_KEY: 'test' do
      results = described_class.new(user: user, subscription_ids: [subscription.id]).perform

      expect(results.first[:status]).to eq(:success)
      expect(WebPush).to have_received(:payload_send)
    end
  end

  it 'skips a browser push subscription with an unsupported endpoint' do
    subscription = create(:notification_subscription, user: user)
    subscription.update_columns(subscription_attributes: { endpoint: 'https://example.com/push', auth: 'test' }) # rubocop:disable Rails/SkipsModelValidations

    with_modified_env VAPID_PUBLIC_KEY: 'test' do
      results = described_class.new(user: user, subscription_ids: [subscription.id]).perform

      expect(results.first[:status]).to eq(:skipped)
      expect(WebPush).not_to have_received(:payload_send)
      expect(subscription.reload).to be_present
    end
  end
end
