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

  describe '#forwarding_address' do
    it 'keeps the token until a domain is configured and never rewrites an issued address' do
      allow(channel.account).to receive(:inbound_email_domain).and_return(false)
      email = create(:channel_email, account: channel.account, forward_to_email: nil)
      token = email.forward_to_email
      expect(token).to match(/\A[0-9a-f]{32}\z/)
      expect(email.forwarding_address(nil)).to be_nil
      expect(email.forwarding_address('inbound.example.test')).to eq("#{token}@inbound.example.test")
      expect(email.reload.forwarding_address('changed.example.test')).to eq("#{token}@inbound.example.test")
    end

    ['@false', '@'].each do |suffix|
      it "repairs a legacy #{suffix} destination before it is used for routing" do
        token = SecureRandom.hex
        channel.update!(forward_to_email: "#{token}#{suffix}")
        destination = channel.forwarding_address('inbound.example.test')
        expect(destination).to eq("#{token}@inbound.example.test")
        expect(EmailChannelFinder.new(Mail.new(to: destination)).perform).to eq(channel)
      end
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
