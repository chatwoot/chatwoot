require 'rails_helper'

RSpec.describe Inboxes::FetchImapEmailsJob do
  include ActiveJob::TestHelper
  include ActionMailbox::TestHelper

  let(:account) { create(:account) }
  let(:imap_email_channel) { create(:channel_email, :imap_email, account: account) }
  let(:channel_with_imap_disabled) { create(:channel_email, :imap_email, imap_enabled: false, account: account) }
  let(:microsoft_imap_email_channel) { create(:channel_email, :microsoft_email) }

  describe '#perform' do
    it 'enqueues the job' do
      expect do
        described_class.perform_later(imap_email_channel, 1)
      end.to have_enqueued_job(described_class).on_queue('scheduled_jobs')
    end

    context 'when IMAP is disabled' do
      it 'does not fetch emails' do
        expect(Imap::FetchEmailService).not_to receive(:new)
        expect(Imap::MicrosoftFetchEmailService).not_to receive(:new)
        described_class.perform_now(channel_with_imap_disabled)
      end
    end

    context 'when IMAP reauthorization is required' do
      it 'does not fetch emails' do
        10.times do
          imap_email_channel.authorization_error!
        end

        expect(Imap::FetchEmailService).not_to receive(:new)
        # Confirm the imap_enabled flag is true to avoid false positives.
        expect(imap_email_channel.imap_enabled?).to be true

        described_class.perform_now(imap_email_channel)
      end
    end

    context 'when the channel is regular imap' do
      it 'calls the imap fetch service' do
        fetch_service = double
        allow(Imap::FetchEmailService).to receive(:new).with(channel: imap_email_channel, interval: 1).and_return(fetch_service)
        allow(fetch_service).to receive(:perform)

        described_class.perform_now(imap_email_channel)
        expect(fetch_service).to have_received(:perform)
      end

      it 'calls the imap fetch service with the correct interval' do
        fetch_service = double
        allow(Imap::FetchEmailService).to receive(:new).with(channel: imap_email_channel, interval: 4).and_return(fetch_service)
        allow(fetch_service).to receive(:perform)

        described_class.perform_now(imap_email_channel, 4)
        expect(fetch_service).to have_received(:perform)
      end
    end

    context 'when the channel is Microsoft' do
      it 'calls the Microsoft fetch service' do
        fetch_service = double
        allow(Imap::MicrosoftFetchEmailService).to receive(:new).with(channel: microsoft_imap_email_channel, interval: 1).and_return(fetch_service)
        allow(fetch_service).to receive(:perform)

        described_class.perform_now(microsoft_imap_email_channel)
        expect(fetch_service).to have_received(:perform)
      end
    end

    context 'when IMAP OAuth errors out' do
      it 'marks the connection as requiring authorization' do
        error_response = double
        oauth_error = OAuth2::Error.new(error_response)

        allow(Imap::MicrosoftFetchEmailService).to receive(:new)
          .with(channel: microsoft_imap_email_channel, interval: 1)
          .and_raise(oauth_error)

        allow(Redis::Alfred).to receive(:incr)

        expect(Redis::Alfred).to receive(:incr)
          .with("AUTHORIZATION_ERROR_COUNT:channel_email:#{microsoft_imap_email_channel.id}")

        described_class.perform_now(microsoft_imap_email_channel)
      end
    end

    context 'when the fetch service returns the email objects' do
      let(:inbound_mail) { instance_double(Mail::Message, message_id: 'message-id') }
      let(:failure_cache_key) { "email_failures:#{inbound_mail.message_id}" }
      let(:second_inbound_mail) { instance_double(Mail::Message, message_id: 'second-message-id') }
      let(:second_failure_cache_key) { "email_failures:#{second_inbound_mail.message_id}" }
      let(:mailbox) { double }
      let(:exception_tracker) { double }
      let(:fetch_service) { double }

      before do
        allow(Imap::ImapMailbox).to receive(:new).and_return(mailbox)
        allow(ChatwootExceptionTracker).to receive(:new).and_return(exception_tracker)

        allow(Imap::FetchEmailService).to receive(:new).with(channel: imap_email_channel, interval: 1).and_return(fetch_service)
        allow(fetch_service).to receive(:perform).and_yield(inbound_mail)
      end

      after do
        Rails.cache.delete(failure_cache_key)
        Rails.cache.delete(second_failure_cache_key)
      end

      it 'calls the mailbox to create emails' do
        allow(mailbox).to receive(:process)

        expect(Imap::FetchEmailService).to receive(:new).with(channel: imap_email_channel, interval: 1).and_return(fetch_service)
        expect(fetch_service).to receive(:perform).and_yield(inbound_mail)
        expect(mailbox).to receive(:process).with(inbound_mail, imap_email_channel)

        described_class.perform_now(imap_email_channel)
      end

      it 'marks the email as failed when processing times out' do
        allow(Timeout).to receive(:timeout).and_raise(Timeout::Error)
        allow(Rails.cache).to receive(:read).and_call_original
        allow(Rails.cache).to receive(:read).with(failure_cache_key).and_return(nil)

        expect(Rails.cache).to receive(:write).with(failure_cache_key, 1, expires_in: 6.hours)

        described_class.perform_now(imap_email_channel)
      end

      [StandardError, SystemStackError].each do |error_class|
        it "tracks a #{error_class} and continues processing the remaining emails" do
          error = error_class.new('processing failed')
          allow(fetch_service).to receive(:perform).and_yield(inbound_mail).and_yield(second_inbound_mail)
          allow(mailbox).to receive(:process).with(inbound_mail, imap_email_channel).and_raise(error)
          allow(mailbox).to receive(:process).with(second_inbound_mail, imap_email_channel)
          allow(exception_tracker).to receive(:capture_exception)
          allow(Rails.cache).to receive(:write).and_call_original

          described_class.perform_now(imap_email_channel)

          expect(Rails.cache).to have_received(:write).with(failure_cache_key, 1, expires_in: 6.hours)
          expect(ChatwootExceptionTracker).to have_received(:new).with(error, account: account)
          expect(exception_tracker).to have_received(:capture_exception)
          expect(mailbox).to have_received(:process).with(second_inbound_mail, imap_email_channel)
        end
      end

      it 'skips emails that have failed multiple times recently' do
        allow(Rails.cache).to receive(:read).and_call_original
        allow(Rails.cache).to receive(:read).with(failure_cache_key).and_return(3)

        expect(mailbox).not_to receive(:process)

        described_class.perform_now(imap_email_channel)
      end

      it 'logs errors if mailbox returns errors' do
        allow(mailbox).to receive(:process).and_raise(StandardError)

        expect(exception_tracker).to receive(:capture_exception)

        described_class.perform_now(imap_email_channel)
      end
    end

    context 'when a body fetch fails partway through a sync' do
      let(:imap) { instance_double(Net::IMAP) }
      let(:first_eml) { Rails.root.join('spec/fixtures/files/only_text.eml').read }
      let(:first_message_id) { Mail.read_from_string(first_eml).message_id }
      let(:second_eml) { first_eml.sub(/^Message-ID:[^\r\n]*/, 'Message-ID: <second-message@example.com>') }
      let(:fetch_error) do
        response_text = Net::IMAP::ResponseText.new(nil, 'Message not available')
        Net::IMAP::NoResponseError.new(Net::IMAP::TaggedResponse.new('RUBY0001', 'NO', response_text, ''))
      end

      before do
        allow(Net::IMAP).to receive(:new).and_return(imap)
        allow(imap).to receive(:authenticate)
        allow(imap).to receive(:select).with('INBOX')
        allow(imap).to receive(:search).and_return([1, 2])
        allow(imap).to receive(:fetch).with([1, 2], 'BODY.PEEK[HEADER]').and_return(
          [Net::IMAP::FetchData.new(1, 'BODY[HEADER]' => first_eml), Net::IMAP::FetchData.new(2, 'BODY[HEADER]' => second_eml)]
        )
        allow(imap).to receive(:fetch).with(1, 'BODY.PEEK[]').and_return([Net::IMAP::FetchData.new(1, 'BODY[]' => first_eml)])
        allow(imap).to receive(:logout)
        allow(imap).to receive(:disconnect)
      end

      it 'keeps the emails saved before the failure, closes the connection, and saves the rest on the next run' do
        allow(imap).to receive(:fetch).with(2, 'BODY.PEEK[]').and_raise(fetch_error)

        described_class.perform_now(imap_email_channel)

        expect(imap_email_channel.inbox.messages.incoming.pluck(:source_id)).to eq([first_message_id])
        expect(imap).to have_received(:disconnect).once

        allow(imap).to receive(:fetch).with(2, 'BODY.PEEK[]').and_return([Net::IMAP::FetchData.new(2, 'BODY[]' => second_eml)])

        described_class.perform_now(imap_email_channel)

        expect(imap).to have_received(:fetch).with(1, 'BODY.PEEK[]').once
        expect(imap_email_channel.inbox.messages.incoming.pluck(:source_id)).to contain_exactly(first_message_id, 'second-message@example.com')
      end
    end

    context 'when the IMAP login fails' do
      let(:imap) { instance_double(Net::IMAP) }
      let(:login_error) do
        response_text = Net::IMAP::ResponseText.new(nil, 'AUTHENTICATE failed')
        Net::IMAP::NoResponseError.new(Net::IMAP::TaggedResponse.new('RUBY0001', 'NO', response_text, ''))
      end

      it 'closes the connection it opened' do
        allow(Net::IMAP).to receive(:new).and_return(imap)
        allow(imap).to receive(:authenticate).and_raise(login_error)
        allow(imap).to receive(:disconnect)

        described_class.perform_now(imap_email_channel)

        expect(imap).to have_received(:disconnect).once
      end
    end
  end
end
