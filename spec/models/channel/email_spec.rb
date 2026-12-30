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

  describe 'email uniqueness' do
    let(:other_account) { create(:account) }

    before { create(:channel_email, email: 'support@example.com') }

    it 'rejects an address that differs only by case from the address of another account' do
      duplicate = build(:channel_email, account: other_account, email: 'Support@Example.com')

      expect(duplicate).not_to be_valid
      expect(duplicate.errors).to be_of_kind(:email, :taken)
    end

    it 'keeps an inbox that already differs only by case editable' do
      existing = build(:channel_email, account: other_account, email: 'Support@example.com')
      existing.save!(validate: false)

      expect(existing.reload.update(smtp_port: 587)).to be(true)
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

  describe '#sends_via_installation_mailer?' do
    it 'returns true for a forwarding inbox' do
      expect(channel.sends_via_installation_mailer?).to be(true)
    end

    it 'returns false when SMTP is enabled' do
      channel.smtp_enabled = true
      expect(channel.sends_via_installation_mailer?).to be(false)
    end

    it 'returns false for an OAuth inbox with IMAP enabled' do
      channel.assign_attributes(imap_enabled: true, provider: 'google')
      expect(channel.sends_via_installation_mailer?).to be(false)
    end

    it 'returns true for an IMAP inbox without SMTP or OAuth' do
      channel.imap_enabled = true
      expect(channel.sends_via_installation_mailer?).to be(true)
    end
  end
end
