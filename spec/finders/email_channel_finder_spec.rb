require 'rails_helper'

describe EmailChannelFinder do
  include ActionMailbox::TestHelper

  let!(:channel_email) { create(:channel_email) }

  describe '#perform' do
    context 'with cc mail' do
      let(:reply_cc_mail) { create_inbound_email_from_fixture('reply_cc.eml') }

      it 'return channel with cc email' do
        channel_email.update(email: 'test@example.com')
        channel = described_class.new(reply_cc_mail.mail).perform
        expect(channel).to eq(channel_email)
      end
    end

    context 'with to mail' do
      let(:reply_mail) { create_inbound_email_from_fixture('reply.eml') }

      it 'return channel with to email' do
        channel_email.update(email: 'test@example.com')
        reply_mail.mail['to'] = 'test@example.com'
        channel = described_class.new(reply_mail.mail).perform
        expect(channel).to eq(channel_email)
      end

      it 'return channel with to+extension email' do
        channel_email.update(email: 'test@example.com')
        reply_mail.mail['to'] = 'test+123@example.com'
        channel = described_class.new(reply_mail.mail).perform
        expect(channel).to eq(channel_email)
      end

      it 'return channel with cc email' do
        channel_email.update(email: 'test@example.com')
        reply_mail.mail['to'] = nil
        reply_mail.mail['cc'] = 'test@example.com'
        channel = described_class.new(reply_mail.mail).perform
        expect(channel).to eq(channel_email)
      end

      it 'return channel with bcc email' do
        channel_email.update(email: 'test@example.com')
        reply_mail.mail['to'] = nil
        reply_mail.mail['bcc'] = 'test@example.com'
        channel = described_class.new(reply_mail.mail).perform
        expect(channel).to eq(channel_email)
      end

      it 'skip bcc email when account is configured to skip BCC processing' do
        channel_email.update(email: 'test@example.com')
        reply_mail.mail['to'] = nil
        reply_mail.mail['bcc'] = 'test@example.com'

        allow(GlobalConfigService).to receive(:load)
          .with('SKIP_INCOMING_BCC_PROCESSING', '')
          .and_return(channel_email.account_id.to_s)

        channel = described_class.new(reply_mail.mail).perform
        expect(channel).to be_nil
      end

      it 'skip bcc email when account is in multiple account ids config' do
        channel_email.update(email: 'test@example.com')
        reply_mail.mail['to'] = nil
        reply_mail.mail['bcc'] = 'test@example.com'

        # Include this account along with other account IDs
        other_account_ids = [123, 456, channel_email.account_id, 789]
        allow(GlobalConfigService).to receive(:load)
          .with('SKIP_INCOMING_BCC_PROCESSING', '')
          .and_return(other_account_ids.join(','))

        channel = described_class.new(reply_mail.mail).perform
        expect(channel).to be_nil
      end

      it 'process bcc email when account is not in skip config' do
        channel_email.update(email: 'test@example.com')
        reply_mail.mail['to'] = nil
        reply_mail.mail['bcc'] = 'test@example.com'

        # Configure other account IDs but not this one
        other_account_ids = [channel_email.account_id + 1, channel_email.account_id + 2, channel_email.account_id + 3]
        allow(GlobalConfigService).to receive(:load)
          .with('SKIP_INCOMING_BCC_PROCESSING', '')
          .and_return(other_account_ids.join(','))

        channel = described_class.new(reply_mail.mail).perform
        expect(channel).to eq(channel_email)
      end

      it 'process bcc email when skip config is empty' do
        channel_email.update(email: 'test@example.com')
        reply_mail.mail['to'] = nil
        reply_mail.mail['bcc'] = 'test@example.com'

        allow(GlobalConfigService).to receive(:load)
          .with('SKIP_INCOMING_BCC_PROCESSING', '')
          .and_return('')

        channel = described_class.new(reply_mail.mail).perform
        expect(channel).to eq(channel_email)
      end

      it 'process bcc email when skip config is nil' do
        channel_email.update(email: 'test@example.com')
        reply_mail.mail['to'] = nil
        reply_mail.mail['bcc'] = 'test@example.com'

        allow(GlobalConfigService).to receive(:load)
          .with('SKIP_INCOMING_BCC_PROCESSING', '')
          .and_return(nil)

        channel = described_class.new(reply_mail.mail).perform
        expect(channel).to eq(channel_email)
      end

      it 'return channel with X-Original-To email' do
        channel_email.update(email: 'test@example.com')
        reply_mail.mail['to'] = nil
        reply_mail.mail['X-Original-To'] = 'test@example.com'
        channel = described_class.new(reply_mail.mail).perform
        expect(channel).to eq(channel_email)
      end

      it 'process X-Original-To email even when account is configured to skip BCC processing' do
        channel_email.update(email: 'test@example.com')
        reply_mail.mail['to'] = nil
        reply_mail.mail['X-Original-To'] = 'test@example.com'

        allow(GlobalConfigService).to receive(:load)
          .with('SKIP_INCOMING_BCC_PROCESSING', '')
          .and_return(channel_email.account_id.to_s)

        channel = described_class.new(reply_mail.mail).perform
        expect(channel).to eq(channel_email)
      end
    end

    context 'when the To address matches a different inbox' do
      let(:reply_mail) { create_inbound_email_from_fixture('reply.eml') }

      before do
        create(:channel_email, account: create(:account), email: 'help@example.com')
        reply_mail.mail['to'] = 'help@example.com'
      end

      it 'returns the channel that owns the forward address in X-Original-To' do
        reply_mail.mail['X-Original-To'] = channel_email.forward_to_email

        expect(described_class.new(reply_mail.mail).perform).to eq(channel_email)
      end

      it 'returns the channel that owns the forward address when X-Original-To is repeated' do
        raw_mail = "X-Original-To: help@example.com\r\nX-Original-To: #{channel_email.forward_to_email}\r\n" \
                   "To: help@example.com\r\nSubject: Order\r\n\r\nHello"

        expect(described_class.new(Mail.new(raw_mail)).perform).to eq(channel_email)
      end
    end

    it 'prefers the envelope recipient when several inbox addresses match' do
      create(:channel_email, account: create(:account), email: 'other@example.com')
      channel_email.update!(email: 'support@example.com')
      mail = Mail.new("X-Original-To: support@example.com\r\nTo: other@example.com\r\nCc: support@example.com\r\n\r\nHello")

      expect(described_class.new(mail).perform).to eq(channel_email)
    end

    it 'ignores a blank X-Original-To header' do
      channel_email.update!(email: 'support@example.com')
      mail = Mail.new("X-Original-To: \r\nTo: support@example.com\r\n\r\nHello")

      expect(described_class.new(mail).perform).to eq(channel_email)
    end
  end
end
