# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join 'spec/models/concerns/reauthorizable_shared.rb'

RSpec.describe Channel::Email do
  let(:channel) { create(:channel_email) }

  describe 'concerns' do
    it_behaves_like 'reauthorizable'

    context 'when prompt_reauthorization!' do
      it 'calls channel notifier mail for email' do
        admin_mailer = double
        mailer_double = double
        expect(AdministratorNotifications::ChannelNotificationsMailer).to receive(:with).and_return(admin_mailer)
        expect(admin_mailer).to receive(:email_disconnect).with(channel.inbox).and_return(mailer_double)
        expect(mailer_double).to receive(:deliver_later)
        channel.prompt_reauthorization!
      end
    end
  end

  it 'has a valid name' do
    expect(channel.name).to eq('Email')
  end

  describe '#sending_email_for' do
    let(:channel) { create(:channel_email, email: 'support@example.com', aliases: ['sales@example.com', 'billing@example.com']) }
    let(:conversation) { create(:conversation, inbox: channel.inbox, account: channel.account) }

    def receive_email(to:, cc: [])
      create(:message, conversation: conversation, account: channel.account, message_type: :incoming,
                       content_attributes: { email: { to: to, cc: cc } })
    end

    it 'returns the alias the last incoming email was addressed to' do
      receive_email(to: ['support@example.com'])
      receive_email(to: ['Sales@Example.com'])

      expect(channel.sending_email_for(conversation)).to eq('sales@example.com')
    end

    it 'returns an alias found in cc' do
      receive_email(to: ['someone@else.com'], cc: ['billing@example.com'])

      expect(channel.sending_email_for(conversation)).to eq('billing@example.com')
    end

    it 'returns the inbox email when the last incoming email was sent to it and an alias' do
      receive_email(to: ['Support@Example.com'], cc: ['sales@example.com'])

      expect(channel.sending_email_for(conversation)).to eq('support@example.com')
    end

    it 'returns the inbox email when the last incoming email was not sent to an alias' do
      receive_email(to: ['sales@example.com'])
      receive_email(to: ['support@example.com'])

      expect(channel.sending_email_for(conversation)).to eq('support@example.com')
    end

    it 'returns the inbox email when the conversation has no incoming email' do
      expect(channel.sending_email_for(conversation)).to eq('support@example.com')
    end

    it 'returns the inbox email when the channel has no aliases' do
      channel.update!(aliases: [])
      receive_email(to: ['sales@example.com'])

      expect(channel.sending_email_for(conversation)).to eq('support@example.com')
    end
  end

  context 'when microsoft?' do
    it 'returns false' do
      expect(channel.microsoft?).to be(false)
    end

    it 'returns true' do
      channel.provider = 'microsoft'
      expect(channel.microsoft?).to be(true)
    end
  end

  context 'when google?' do
    it 'returns false' do
      expect(channel.google?).to be(false)
    end

    it 'returns true' do
      channel.provider = 'google'
      expect(channel.google?).to be(true)
    end
  end
end
