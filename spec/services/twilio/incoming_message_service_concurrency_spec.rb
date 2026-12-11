require 'rails_helper'
require 'timeout'

describe Twilio::IncomingMessageService do
  # Each delivery runs on its own database connection, so both must see committed setup.
  self.use_transactional_tests = false

  let(:account) { create(:account) }
  let(:twilio_channel) do
    create(:channel_twilio_sms, account: account, account_sid: 'ACxxx', inbox: create(:inbox, account: account, greeting_enabled: false))
  end
  let(:contact) { create(:contact, account: account, phone_number: '+12345') }
  let(:contact_inbox) { create(:contact_inbox, source_id: '+12345', contact: contact, inbox: twilio_channel.inbox) }
  let(:params) do
    {
      SmsSid: 'SMsimultaneous',
      From: '+12345',
      AccountSid: 'ACxxx',
      MessagingServiceSid: twilio_channel.messaging_service_sid,
      Body: 'Delivered twice at once'
    }
  end

  after do
    users = account.users.to_a
    perform_enqueued_jobs(only: ActiveRecord::DestroyAssociationAsyncJob) do
      account.conversations.destroy_all
      account.contacts.destroy_all
      account.inboxes.destroy_all
      account.destroy!
      users.each(&:destroy!)
    end
  end

  it 'stores the message once when a second delivery arrives while the first is still saving it' do
    contact_inbox
    first_delivery_saving = Queue.new
    finish_first_delivery = Queue.new
    first_service = described_class.new(params: params)
    allow(first_service).to receive(:set_conversation).and_wrap_original do |method|
      first_delivery_saving << true
      Timeout.timeout(10) { finish_first_delivery.pop }
      method.call
    end

    first_delivery = Thread.new do
      ActiveRecord::Base.connection_pool.with_connection { first_service.perform }
    end

    begin
      Timeout.timeout(10) { first_delivery_saving.pop }
      second_delivery = Thread.new do
        ActiveRecord::Base.connection_pool.with_connection { described_class.new(params: params).perform }
      end
      # Without the lock the second delivery passes its check, stores its copy and finishes here.
      # With it, the second delivery is still waiting for the first to commit.
      expect(second_delivery.join(2)).to be_nil
      finish_first_delivery << true
      first_delivery.value
      second_delivery.value
    ensure
      finish_first_delivery << true
      first_delivery.join(15)
      second_delivery&.join(15)
    end

    expect(twilio_channel.inbox.messages.where(source_id: 'SMsimultaneous').count).to eq(1)
    expect(twilio_channel.inbox.conversations.count).to eq(1)
  end
end
