require 'rails_helper'

RSpec.describe Imap::FetchEmailService do
  include ActionMailbox::TestHelper
  let(:logger) { instance_double(ActiveSupport::Logger, info: true, warn: true, error: true) }
  let(:account) { create(:account) }
  let(:header_fetch_attr) { Imap::BaseFetchEmailService::HEADER_FETCH_ATTR }
  let(:header_response_key) { 'BODY[HEADER.FIELDS (MESSAGE-ID FROM REPLY-TO X-ORIGINAL-SENDER)]' }
  let(:imap_email_channel) { create(:channel_email, :imap_email, account: account) }
  let(:imap) { instance_double(Net::IMAP) }
  let(:eml_content_with_message_id) { Rails.root.join('spec/fixtures/files/only_text.eml').read }
  let(:eml_content_without_message_id) { eml_content_with_message_id.sub(/^Message-ID:.*\n/, '') }

  describe '#perform' do
    before do
      allow(Rails).to receive(:logger).and_return(logger)
      allow(Net::IMAP).to receive(:new).with(
        imap_email_channel.imap_address, port: imap_email_channel.imap_port, ssl: imap_email_channel.imap_enable_ssl
      ).and_return(imap)
      allow(imap).to receive(:authenticate).with(
        'plain', imap_email_channel.imap_login, imap_email_channel.imap_password
      )
      allow(imap).to receive(:select).with('INBOX')
      allow(imap).to receive(:disconnect)
    end

    context 'when using CRAM-MD5 authentication' do
      let(:cram_md5_channel) { create(:channel_email, :imap_email, account: account, imap_authentication: 'cram-md5') }

      before do
        allow(Net::IMAP).to receive(:new).with(
          cram_md5_channel.imap_address, port: cram_md5_channel.imap_port, ssl: cram_md5_channel.imap_enable_ssl
        ).and_return(imap)
        allow(imap).to receive(:authenticate).with(
          'CRAM-MD5', cram_md5_channel.imap_login, cram_md5_channel.imap_password
        )
        allow(imap).to receive(:select).with('INBOX')
      end

      it 'uses CRAM-MD5 authentication' do
        travel_to '26.10.2020 10:00'.to_datetime do
          allow(imap).to receive(:search).with(%w[SINCE 25-Oct-2020]).and_return([])
          allow(imap).to receive(:logout)

          described_class.new(channel: cram_md5_channel).perform

          expect(imap).to have_received(:authenticate).with(
            'CRAM-MD5', cram_md5_channel.imap_login, cram_md5_channel.imap_password
          )
        end
      end
    end

    context 'when using LOGIN authentication' do
      let(:login_channel) { create(:channel_email, :imap_email, account: account, imap_authentication: 'login') }

      before do
        allow(Net::IMAP).to receive(:new).with(
          login_channel.imap_address, port: login_channel.imap_port, ssl: login_channel.imap_enable_ssl
        ).and_return(imap)
        allow(imap).to receive(:login).with(
          login_channel.imap_login, login_channel.imap_password
        )
        allow(imap).to receive(:select).with('INBOX')
      end

      it 'uses LOGIN authentication' do
        travel_to '26.10.2020 10:00'.to_datetime do
          allow(imap).to receive(:search).with(%w[SINCE 25-Oct-2020]).and_return([])
          allow(imap).to receive(:logout)

          described_class.new(channel: login_channel).perform

          expect(imap).to have_received(:login).with(
            login_channel.imap_login, login_channel.imap_password
          )
        end
      end
    end

    context 'when new emails are available in the mailbox' do
      it 'fetches the emails and returns the emails that are not present in the db' do
        travel_to '26.10.2020 10:00'.to_datetime do
          email_object = create_inbound_email_from_fixture('only_text.eml')
          email_header = Net::IMAP::FetchData.new(1, header_response_key => eml_content_with_message_id)
          imap_fetch_mail = Net::IMAP::FetchData.new(1, 'BODY[]' => eml_content_with_message_id)

          allow(imap).to receive(:search).with(%w[SINCE 25-Oct-2020]).and_return([1])
          allow(imap).to receive(:fetch).with([1], header_fetch_attr).and_return([email_header])
          allow(imap).to receive(:fetch).with(1, 'BODY.PEEK[]').and_return([imap_fetch_mail])
          allow(imap).to receive(:logout)

          result = []
          described_class.new(channel: imap_email_channel).perform { |mail| result << mail }

          expect(result.length).to eq 1
          expect(result[0].message_id).to eq email_object.message_id
          expect(imap).to have_received(:search).with(%w[SINCE 25-Oct-2020])
          expect(imap).to have_received(:fetch).with([1], header_fetch_attr)
          expect(imap).to have_received(:fetch).with(1, 'BODY.PEEK[]')
          expect(logger).to have_received(:info).with("[IMAP::FETCH_EMAIL_SERVICE] Fetching mails from #{imap_email_channel.email}, found 1.")
          expect(imap).to have_received(:logout)
        end
      end

      it 'fetches the emails and returns the mail objects that are not present in the db' do
        travel_to '26.10.2020 10:00'.to_datetime do
          email_object = create_inbound_email_from_fixture('only_text.eml')
          create(:message, source_id: email_object.message_id, account: account, inbox: imap_email_channel.inbox)

          email_header = Net::IMAP::FetchData.new(1, header_response_key => eml_content_with_message_id)

          allow(imap).to receive(:search).with(%w[SINCE 25-Oct-2020]).and_return([1])
          allow(imap).to receive(:fetch).with([1], header_fetch_attr).and_return([email_header])
          allow(imap).to receive(:logout)

          result = []
          described_class.new(channel: imap_email_channel).perform { |mail| result << mail }

          expect(result.length).to eq 0
          expect(imap).to have_received(:search).with(%w[SINCE 25-Oct-2020])
          expect(imap).to have_received(:fetch).with([1], header_fetch_attr)
          expect(imap).not_to have_received(:fetch).with(1, 'BODY.PEEK[]')
        end
      end

      it 'does not return recently deleted emails' do
        travel_to '26.10.2020 10:00'.to_datetime do
          email_object = create_inbound_email_from_fixture('only_text.eml')
          email_header = Net::IMAP::FetchData.new(1, header_response_key => eml_content_with_message_id)
          redis_key = format(Redis::RedisKeys::IMAP_DELETED_MESSAGE,
                             inbox_id: imap_email_channel.inbox.id,
                             message_id_digest: Digest::SHA256.hexdigest(email_object.message_id))

          Imap::DeletedMessageTracker.new(inbox: imap_email_channel.inbox).record([email_object.message_id])
          allow(imap).to receive(:search).with(%w[SINCE 25-Oct-2020]).and_return([1])
          allow(imap).to receive(:fetch).with([1], header_fetch_attr).and_return([email_header])
          allow(imap).to receive(:logout)

          result = []
          described_class.new(channel: imap_email_channel).perform { |mail| result << mail }

          expect(result).to be_empty
          expect(imap).not_to have_received(:fetch).with(1, 'RFC822')
        ensure
          Redis::Alfred.delete(redis_key) if redis_key
        end
      end

      it 'reads the header fields when the server spells the response section differently' do
        travel_to '26.10.2020 10:00'.to_datetime do
          email_object = create_inbound_email_from_fixture('only_text.eml')
          email_header = Net::IMAP::FetchData.new(1, 'BODY[HEADER.FIELDS ("Message-ID" "From")]' => eml_content_with_message_id)
          imap_fetch_mail = Net::IMAP::FetchData.new(1, 'BODY[]' => eml_content_with_message_id)

          allow(imap).to receive(:search).with(%w[SINCE 25-Oct-2020]).and_return([1])
          allow(imap).to receive(:fetch).with([1], header_fetch_attr).and_return([email_header])
          allow(imap).to receive(:fetch).with(1, 'BODY.PEEK[]').and_return([imap_fetch_mail])
          allow(imap).to receive(:logout)

          result = []
          described_class.new(channel: imap_email_channel).perform { |mail| result << mail }

          expect(result.map(&:message_id)).to eq [email_object.message_id]
        end
      end

      it 'refetches full headers only for emails whose header section came back empty' do
        travel_to '26.10.2020 10:00'.to_datetime do
          second_eml = eml_content_with_message_id.sub(/^Message-ID:[^\r\n]*/, 'Message-ID: <second@example.com>')
          headers = [
            Net::IMAP::FetchData.new(1, header_response_key => "\r\n"),
            Net::IMAP::FetchData.new(2, header_response_key => second_eml)
          ]
          full_header = Net::IMAP::FetchData.new(1, 'BODY[HEADER]' => eml_content_with_message_id)

          allow(imap).to receive(:search).with(%w[SINCE 25-Oct-2020]).and_return([1, 2])
          allow(imap).to receive(:fetch).with([1, 2], header_fetch_attr).and_return(headers)
          allow(imap).to receive(:fetch).with([1], 'BODY.PEEK[HEADER]').and_return([full_header])
          allow(imap).to receive(:fetch).with(1, 'BODY.PEEK[]').and_return([Net::IMAP::FetchData.new(1, 'BODY[]' => eml_content_with_message_id)])
          allow(imap).to receive(:fetch).with(2, 'BODY.PEEK[]').and_return([Net::IMAP::FetchData.new(2, 'BODY[]' => second_eml)])
          allow(imap).to receive(:logout)

          result = []
          described_class.new(channel: imap_email_channel).perform { |mail| result << mail }

          expect(result.map(&:message_id)).to eq [Mail.read_from_string(eml_content_with_message_id).message_id, 'second@example.com']
          expect(imap).to have_received(:fetch).with([1], 'BODY.PEEK[HEADER]').once
          expect(logger).to have_received(:warn).with(
            "[IMAP::FETCH_EMAIL_SERVICE] Empty HEADER.FIELDS section for 1 of 2 emails from #{imap_email_channel.email} " \
            "on #{imap_email_channel.imap_address}, fetching full headers."
          )
        end
      end

      it 'does not refetch full headers when every header section has content' do
        travel_to '26.10.2020 10:00'.to_datetime do
          email_header = Net::IMAP::FetchData.new(1, header_response_key => eml_content_with_message_id)

          allow(imap).to receive(:search).with(%w[SINCE 25-Oct-2020]).and_return([1])
          allow(imap).to receive(:fetch).with([1], header_fetch_attr).and_return([email_header])
          allow(imap).to receive(:fetch).with(1, 'BODY.PEEK[]').and_return([Net::IMAP::FetchData.new(1, 'BODY[]' => eml_content_with_message_id)])
          allow(imap).to receive(:logout)

          described_class.new(channel: imap_email_channel).perform { |_mail| nil }

          expect(imap).not_to have_received(:fetch).with(anything, 'BODY.PEEK[HEADER]')
          expect(logger).not_to have_received(:warn)
        end
      end

      it 'checks a header batch for saved and deleted emails with one query and one Redis round trip' do
        travel_to '26.10.2020 10:00'.to_datetime do
          saved_eml, deleted_eml, new_eml = %w[saved deleted new].map do |name|
            eml_content_with_message_id.sub(/^Message-ID:[^\r\n]*/, "Message-ID: <#{name}@example.com>")
          end
          create(:message, source_id: 'saved@example.com', account: account, inbox: imap_email_channel.inbox)
          tracker = Imap::DeletedMessageTracker.new(inbox: imap_email_channel.inbox)
          tracker.record(['deleted@example.com'])
          headers = [saved_eml, deleted_eml, new_eml].each_with_index.map do |eml, index|
            Net::IMAP::FetchData.new(index + 1, header_response_key => eml)
          end

          allow(imap).to receive(:search).with(%w[SINCE 25-Oct-2020]).and_return([1, 2, 3])
          allow(imap).to receive(:fetch).with([1, 2, 3], header_fetch_attr).and_return(headers)
          allow(imap).to receive(:fetch).with(3, 'BODY.PEEK[]').and_return([Net::IMAP::FetchData.new(3, 'BODY[]' => new_eml)])
          allow(imap).to receive(:logout)
          allow(Imap::DeletedMessageTracker).to receive(:new).and_return(tracker)
          allow(tracker).to receive(:deleted_ids).and_call_original

          source_id_queries = 0
          count_queries = lambda do |*, payload|
            source_id_queries += 1 if payload[:sql].include?('"messages"') && payload[:sql].include?('"source_id"')
          end
          result = []
          ActiveSupport::Notifications.subscribed(count_queries, 'sql.active_record') do
            described_class.new(channel: imap_email_channel).perform { |mail| result << mail }
          end

          expect(result.map(&:message_id)).to eq ['new@example.com']
          # One query for the header batch, one re-check right before the body download.
          expect(source_id_queries).to eq 2
          expect(tracker).to have_received(:deleted_ids).with(%w[deleted@example.com new@example.com]).once
          expect(imap).not_to have_received(:fetch).with(1, 'BODY.PEEK[]')
          expect(imap).not_to have_received(:fetch).with(2, 'BODY.PEEK[]')
        ensure
          tracker&.instance_variable_get(:@inbox) && Redis::Alfred.delete(
            format(Redis::RedisKeys::IMAP_DELETED_MESSAGE, inbox_id: imap_email_channel.inbox.id,
                                                           message_id_digest: Digest::SHA256.hexdigest('deleted@example.com'))
          )
        end
      end

      it 'does not count emails without message ids toward the sync limit' do
        travel_to '26.10.2020 10:00'.to_datetime do
          email_object = create_inbound_email_from_fixture('only_text.eml')
          max_messages_per_sync = Imap::BaseFetchEmailService::MAX_MESSAGES_PER_SYNC
          empty_message_id_seq_nums = (1..max_messages_per_sync).to_a
          valid_message_seq_num = max_messages_per_sync + 1
          empty_message_id_headers = empty_message_id_seq_nums.map do |seq_num|
            Net::IMAP::FetchData.new(seq_num, header_response_key => eml_content_without_message_id)
          end
          valid_email_header = Net::IMAP::FetchData.new(valid_message_seq_num, header_response_key => eml_content_with_message_id)
          imap_fetch_mail = Net::IMAP::FetchData.new(valid_message_seq_num, 'BODY[]' => eml_content_with_message_id)

          allow(imap).to receive(:search).with(%w[SINCE 25-Oct-2020]).and_return(empty_message_id_seq_nums + [valid_message_seq_num])
          allow(imap).to receive(:fetch).with(empty_message_id_seq_nums, header_fetch_attr).and_return(empty_message_id_headers)
          allow(imap).to receive(:fetch).with([valid_message_seq_num], header_fetch_attr).and_return([valid_email_header])
          allow(imap).to receive(:fetch).with(valid_message_seq_num, 'BODY.PEEK[]').and_return([imap_fetch_mail])
          allow(imap).to receive(:logout)

          result = []
          described_class.new(channel: imap_email_channel).perform { |mail| result << mail }

          expect(result.length).to eq 1
          expect(result[0].message_id).to eq email_object.message_id
          expect(imap).to have_received(:fetch).with(empty_message_id_seq_nums, header_fetch_attr)
          expect(imap).to have_received(:fetch).with([valid_message_seq_num], header_fetch_attr)
          expect(imap).to have_received(:fetch).with(valid_message_seq_num, 'BODY.PEEK[]')
        end
      end

      it 'hands over each email before fetching the body of the next one' do
        travel_to '26.10.2020 10:00'.to_datetime do
          first_message_id = Mail.read_from_string(eml_content_with_message_id).message_id
          second_eml_content = eml_content_with_message_id.sub(/^Message-ID:[^\r\n]*/, 'Message-ID: <second-message@example.com>')
          headers = [
            Net::IMAP::FetchData.new(1, header_response_key => eml_content_with_message_id),
            Net::IMAP::FetchData.new(2, header_response_key => second_eml_content)
          ]
          events = []

          allow(imap).to receive(:search).with(%w[SINCE 25-Oct-2020]).and_return([1, 2])
          allow(imap).to receive(:fetch).with([1, 2], header_fetch_attr).and_return(headers)
          allow(imap).to receive(:fetch).with(1, 'BODY.PEEK[]') do
            events << 'fetched 1'
            [Net::IMAP::FetchData.new(1, 'BODY[]' => eml_content_with_message_id)]
          end
          allow(imap).to receive(:fetch).with(2, 'BODY.PEEK[]') do
            events << 'fetched 2'
            [Net::IMAP::FetchData.new(2, 'BODY[]' => second_eml_content)]
          end
          allow(imap).to receive(:logout)

          described_class.new(channel: imap_email_channel).perform { |mail| events << "handed over #{mail.message_id}" }

          expect(events).to eq(['fetched 1', "handed over #{first_message_id}", 'fetched 2', 'handed over second-message@example.com'])
        end
      end
    end
  end

  describe 'connection destination' do
    let(:private_channel) { create(:channel_email, :imap_email, account: account, imap_address: '127.0.0.1', imap_port: 143) }

    before { allow(Socket).to receive(:tcp).and_raise(Errno::ECONNREFUSED) }

    it 'does not connect to a private host on cloud' do
      allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(true)

      expect { described_class.new(channel: private_channel).perform }.to raise_error(SafeMailServer::DisallowedAddressError)
      expect(Socket).not_to have_received(:tcp)
    end

    it 'connects to a private host when self-hosted' do
      allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(false)

      expect { described_class.new(channel: private_channel).perform }.to raise_error(Errno::ECONNREFUSED)
      expect(Socket).to have_received(:tcp).with('127.0.0.1', 143, connect_timeout: anything)
    end
  end
end
