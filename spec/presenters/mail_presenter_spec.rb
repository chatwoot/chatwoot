require 'rails_helper'
RSpec.describe MailPresenter do
  include ActionMailbox::TestHelper

  describe 'parsed mail decorator' do
    let(:mail) { create_inbound_email_from_fixture('welcome.eml').mail }
    let(:multiple_in_reply_to_mail) { create_inbound_email_from_fixture('multiple_in_reply_to.eml').mail }
    let(:mail_without_in_reply_to) { create_inbound_email_from_fixture('reply_cc.eml').mail }
    let(:html_mail) { create_inbound_email_from_fixture('welcome_html.eml').mail }
    let(:ascii_mail) { create_inbound_email_from_fixture('non_utf_encoded_mail.eml').mail }
    let(:decorated_mail) { described_class.new(mail) }

    let(:mail_with_no_subject) { create_inbound_email_from_fixture('mail_with_no_subject.eml').mail }
    let(:decorated_mail_with_no_subject) { described_class.new(mail_with_no_subject) }

    it 'give default subject line if mail subject is empty' do
      expect(decorated_mail_with_no_subject.subject).to eq('')
    end

    it 'give utf8 encoded content' do
      expect(decorated_mail.subject).to eq("Discussion: Let's debate these attachments")
      expect(decorated_mail.text_content[:full]).to eq("Let's talk about these images:\n\n")
    end

    it 'give decoded blob attachments' do
      decorated_mail.attachments.each do |attachment|
        expect(attachment.keys).to eq([:original, :blob])
        expect(attachment[:blob].class.name).to eq('ActiveStorage::Blob')
      end
    end

    it 'give number of attachments of the mail' do
      expect(decorated_mail.number_of_attachments).to eq(2)
    end

    context 'when the whole body of the mail is a file' do
      let(:mail) { create_inbound_email_from_fixture('standalone_attachment.eml').mail }

      it 'returns the body as an attachment' do
        attachments = decorated_mail.attachments

        expect(attachments.length).to eq(1)
        expect(attachments.first[:blob].filename.to_s).to eq('Købsordre_1001.PDF')
        expect(attachments.first[:blob].content_type).to eq('application/pdf')
        expect(attachments.first[:blob].download).to eq(mail.decoded)
        expect(decorated_mail.number_of_attachments).to eq(1)
      end

      it 'returns a file named only in the content disposition' do
        mail.content_type = 'application/pdf'
        mail.content_disposition = 'attachment; filename="order.pdf"'

        expect(decorated_mail.attachments.first[:blob].filename.to_s).to eq('order.pdf')
      end

      it 'returns a file with multipart in its name' do
        mail.content_type = 'application/pdf; name="multipart-order.pdf"'

        expect(decorated_mail.number_of_attachments).to eq(1)
      end

      it 'does not return a text or html body that has a filename' do
        ['text/plain; name="order.txt"', 'text/html; name="order.html"'].each do |content_type|
          mail.content_type = content_type

          expect(described_class.new(mail).number_of_attachments).to eq(0)
        end
      end

      it 'does not return a multipart mail that has no parts' do
        mail.content_type = 'multipart/mixed; name="order"; boundary="missing"'

        expect(decorated_mail.number_of_attachments).to eq(0)
      end
    end

    it 'give the serialized data of the email to be stored in the message' do
      data = decorated_mail.serialized_data
      expect(data.keys).to eq([
                                :bcc,
                                :cc,
                                :content_type,
                                :date,
                                :from,
                                :headers,
                                :html_content,
                                :in_reply_to,
                                :message_id,
                                :multipart,
                                :number_of_attachments,
                                :references,
                                :subject,
                                :text_content,
                                :to,
                                :auto_reply
                              ])
      expect(data[:content_type]).to include('multipart/alternative')
      expect(data[:date].to_s).to eq('2020-04-20T04:20:20-04:00')
      expect(data[:message_id]).to eq(mail.message_id)
      expect(data[:multipart]).to be(true)
      expect(data[:subject]).to eq(decorated_mail.subject)
      expect(data[:auto_reply]).to eq(decorated_mail.auto_reply?)
    end

    it 'includes forwarded headers in serialized_data' do
      mail_with_headers = Mail.new do
        from 'Sender <sender@example.com>'
        to 'Inbox <inbox@example.com>'
        subject :header
        body 'Hi'
        header['X-Original-From'] = 'Original <original@example.com>'
        header['X-Original-Sender'] = 'original@example.com'
        header['X-Forwarded-For'] = 'forwarder@example.com'
      end

      data = described_class.new(mail_with_headers).serialized_data

      expect(data[:headers]).to eq(
        'x-original-from' => 'Original <original@example.com>',
        'x-original-sender' => 'original@example.com',
        'x-forwarded-for' => 'forwarder@example.com'
      )
    end

    it 'returns nil headers when forwarding headers are missing' do
      mail_without_headers = Mail.new do
        from 'Sender <sender@example.com>'
        to 'Inbox <inbox@example.com>'
        subject :header
        body 'Hi'
      end

      data = described_class.new(mail_without_headers).serialized_data

      expect(data[:headers]).to be_nil
    end

    describe 'repeated headers' do
      # The mail gem returns an Array of fields for a repeated header. The presenter reads the topmost copy.
      let(:mail_with_repeated_headers) do
        Mail.new(<<~MAIL)
          From: Sender <sender@example.com>
          Subject: Forwarded twice
          X-Original-From: First Original <first.original@example.com>
          X-Original-From: Second Original <second.original@example.com>
          X-Original-Sender: first.sender@example.com
          X-Original-Sender: second.sender@example.com
          X-Forwarded-For: mailbox@example.com inbox@reply.example.com
          X-Forwarded-For: alias@example.com mailbox@example.com
          X-Failed-Recipients: first.failed@example.com
          X-Failed-Recipients: second.failed@example.com
          Auto-Submitted: auto-replied
          Auto-Submitted: no

          Hi
        MAIL
      end
      let(:presenter) { described_class.new(mail_with_repeated_headers) }

      it 'serializes the topmost value of each repeated forwarding header' do
        expect(presenter.serialized_data[:headers]).to eq(
          'x-original-from' => 'First Original <first.original@example.com>',
          'x-original-sender' => 'first.sender@example.com',
          'x-forwarded-for' => 'mailbox@example.com inbox@reply.example.com'
        )
      end

      it 'uses the topmost X-Original-Sender as the original sender' do
        expect(presenter.original_sender).to eq('first.sender@example.com')
      end

      it 'uses the topmost X-Forwarded-For as the receiver when To is missing' do
        expect(presenter.mail_receiver).to eq(['mailbox@example.com inbox@reply.example.com'])
      end

      it 'treats the mail as bounced when X-Failed-Recipients is repeated' do
        expect(presenter.bounced?).to be(true)
      end

      it 'uses the topmost Auto-Submitted to detect auto replies' do
        expect(presenter.auto_reply?).to be(true)
      end

      it 'uses the topmost X-Autoreply to detect auto replies' do
        mail = Mail.new("From: sender@example.com\nX-Autoreply: yes\nX-Autoreply: no\n\nHi")

        expect(described_class.new(mail).auto_reply?).to be(true)
      end
    end

    it 'give email from in downcased format' do
      expect(decorated_mail.from.first.eql?(mail.from.first.downcase)).to be true
    end

    describe '#from' do
      let(:mail_with_sender) { Mail.new { from 'Sender <SENDER@EXAMPLE.COM>' } }

      it 'drops blank reply-to entries and keeps valid reply-to addresses' do
        allow(mail_with_sender).to receive(:reply_to).and_return([nil, '', 'REPLY@EXAMPLE.COM'])

        expect(described_class.new(mail_with_sender).from).to eq(['reply@example.com'])
      end

      it 'falls back to from when reply-to has no usable addresses' do
        allow(mail_with_sender).to receive(:reply_to).and_return([nil, ''])

        expect(described_class.new(mail_with_sender).from).to eq(['sender@example.com'])
      end

      it 'drops blank entries from the from list' do
        allow(mail_with_sender).to receive(:reply_to).and_return(nil)
        allow(mail_with_sender).to receive(:from).and_return([nil, '', 'SENDER@EXAMPLE.COM'])

        expect(described_class.new(mail_with_sender).from).to eq(['sender@example.com'])
      end

      it 'returns no addresses when both lists lack a sender' do
        empty_mail = Mail.new
        allow(empty_mail).to receive(:reply_to).and_return([nil, ''])
        allow(empty_mail).to receive(:from).and_return([nil, ''])

        expect(described_class.new(empty_mail).from).to eq([])
      end
    end

    it 'parse html content in the mail' do
      decorated_html_mail = described_class.new(html_mail)
      expect(decorated_html_mail.subject).to eq('Fwd: How good are you in English? How did you improve your English?')
      expect(decorated_html_mail.text_content[:reply][0..70]).to eq(
        "I'm learning English as a first language for the past 13 years, but to "
      )
    end

    it 'encodes email to UTF-8' do
      decorated_html_mail = described_class.new(ascii_mail)
      expect(decorated_html_mail.subject).to eq('أهلين عميلنا الكريم ')
      expect(decorated_html_mail.text_content[:reply][0..70]).to eq(
        'أنظروا، أنا أحتاجها فقط لتقوم بالتدقيق في مقالتي الشخصية'
      )
    end

    describe 'body split around an attached file' do
      def split_mail(mime_type, above:, below:)
        Mail.new(<<~MAIL)
          From: Sender <sender@example.com>
          Subject: Help
          MIME-Version: 1.0
          Content-Type: multipart/mixed; boundary="split"

          --split
          Content-Type: #{mime_type}; charset=utf-8

          #{above}
          --split
          Content-Type: text/plain; name="info.txt"
          Content-Disposition: attachment; filename="info.txt"

          Device info
          --split
          Content-Type: #{mime_type}; charset=utf-8

          #{below}
          --split--
        MAIL
      end

      it 'returns the text below the file when the text above it is blank' do
        presenter = described_class.new(split_mail('text/plain', above: '', below: 'How do I cancel?'))

        expect(presenter.text_content[:reply]).to eq('How do I cancel?')
        expect(presenter.text_content[:full]).to eq('How do I cancel?')
        expect(presenter.number_of_attachments).to eq(1)
      end

      it 'returns the text above and below the file in order' do
        presenter = described_class.new(split_mail('text/plain', above: 'Hello', below: 'How do I cancel?'))

        expect(presenter.text_content[:reply]).to eq("Hello\nHow do I cancel?")
      end

      it 'returns the html above and below the file in order' do
        presenter = described_class.new(split_mail('text/html', above: '<p>Hello</p>', below: '<p>How do I cancel?</p>'))

        expect(presenter.html_content[:full]).to eq("<p>Hello</p>\n<p>How do I cancel?</p>")
        expect(presenter.html_content[:reply]).to eq("Hello\n\nHow do I cancel?")
      end
    end

    describe '#in_reply_to' do
      context 'when "in_reply_to" is an array' do
        it 'returns the first value from the array' do
          mail_presenter = described_class.new(multiple_in_reply_to_mail)
          expect(mail_presenter.in_reply_to).to eq('4e6e35f5a38b4_479f13bb90078171@small-app-01.mail')
        end
      end

      context 'when "in_reply_to" is not an array' do
        it 'returns the value as is' do
          mail_presenter = described_class.new(mail)
          expect(mail_presenter.in_reply_to).to eq('4e6e35f5a38b4_479f13bb90078178@small-app-01.mail')
        end
      end

      context 'when "in_reply_to" is blank' do
        it 'returns nil' do
          mail_presenter = described_class.new(mail_without_in_reply_to)
          expect(mail_presenter.in_reply_to).to be_nil
        end
      end
    end

    describe '#references' do
      let(:references_mail) { create_inbound_email_from_fixture('references.eml').mail }
      let(:mail_presenter_with_references) { described_class.new(references_mail) }

      context 'when mail has references' do
        it 'returns an array of reference IDs' do
          expect(mail_presenter_with_references.references).to eq(['4e6e35f5a38b4_479f13bb90078178@small-app-01.mail', 'test-reference-id'])
        end
      end

      context 'when mail has no references' do
        it 'returns an empty array' do
          mail_presenter = described_class.new(mail_without_in_reply_to)
          expect(mail_presenter.references).to eq([])
        end
      end

      context 'when references are included in serialized_data' do
        it 'includes references in the serialized data' do
          data = mail_presenter_with_references.serialized_data
          expect(data[:references]).to eq(['4e6e35f5a38b4_479f13bb90078178@small-app-01.mail', 'test-reference-id'])
        end
      end
    end

    describe 'auto_reply?' do
      let(:auto_reply_mail) { create_inbound_email_from_fixture('auto_reply.eml').mail }
      let(:auto_reply_with_auto_submitted_mail) { create_inbound_email_from_fixture('auto_reply_with_auto_submitted.eml').mail }
      let(:decorated_auto_reply_mail) { described_class.new(auto_reply_mail) }
      let(:decorated_auto_reply_with_auto_submitted_mail) { described_class.new(auto_reply_with_auto_submitted_mail) }

      it 'returns true for auto-reply emails' do
        expect(decorated_auto_reply_mail.auto_reply?).to be true
        expect(decorated_auto_reply_with_auto_submitted_mail.auto_reply?).to be true
      end

      it 'includes auto_reply status in serialized_data' do
        expect(decorated_auto_reply_mail.serialized_data[:auto_reply]).to be true
        expect(decorated_mail.serialized_data[:auto_reply]).to be_falsey
      end
    end

    describe '#mail_receiver' do
      context 'when mail has both To and Cc recipients' do
        let(:mail_with_to_and_cc) do
          Mail.new do
            from 'Sender <sender@example.com>'
            to 'to@example.com'
            cc 'cc@example.com'
            subject :header
            body 'Hi'
          end
        end

        it 'returns To and Cc recipients' do
          expect(described_class.new(mail_with_to_and_cc).mail_receiver).to eq(%w[to@example.com cc@example.com])
        end
      end

      context 'when mail has Cc but no To recipients' do
        let(:mail_with_cc_only) do
          Mail.new do
            from 'Sender <sender@example.com>'
            cc 'cc@example.com'
            subject :header
            body 'Hi'
          end
        end

        it 'returns Cc recipients' do
          expect(described_class.new(mail_with_cc_only).mail_receiver).to eq(['cc@example.com'])
        end
      end

      context 'when mail has no To or Cc recipients' do
        let(:mail_with_forwarded_header) do
          Mail.new do
            from 'Sender <sender@example.com>'
            subject :header
            body 'Hi'
            header['X-Forwarded-For'] = 'forwarder@example.com'
          end
        end

        let(:mail_without_recipients) do
          Mail.new do
            from 'Sender <sender@example.com>'
            subject :header
            body 'Hi'
          end
        end

        it 'falls back to the X-Forwarded-For header' do
          expect(described_class.new(mail_with_forwarded_header).mail_receiver).to eq(['forwarder@example.com'])
        end

        it 'returns an empty array' do
          expect(described_class.new(mail_without_recipients).mail_receiver).to eq([])
        end
      end
    end

    describe 'malformed sender headers' do
      let(:mail_with_malformed_from) do
        Mail.new do
          header['From'] = 'Kevin McDonald <info@example.com'
          to 'Inbox <inbox@example.com>'
          subject :header
          body 'Hi'
        end
      end

      let(:mail_with_malformed_reply_to) do
        Mail.new do
          from 'Sender <sender@example.com>'
          to 'Inbox <inbox@example.com>'
          subject :header
          body 'Hi'
          header['Reply-To'] = 'Reply User <reply@example.com'
        end
      end

      let(:mail_with_original_sender_header) do
        Mail.new do
          from 'Sender <sender@example.com>'
          to 'Inbox <inbox@example.com>'
          subject :header
          body 'Hi'
          header['Reply-To'] = 'Reply User <reply@example.com'
          header['X-Original-Sender'] = 'Forwarded Sender <forwarded.sender@example.com>'
        end
      end

      let(:mail_with_invalid_original_sender_header) do
        Mail.new do
          from 'Sender <sender@example.com>'
          to 'Inbox <inbox@example.com>'
          subject :header
          body 'Hi'
          header['Reply-To'] = 'Reply User <reply@example.com'
          header['X-Original-Sender'] = 'not an email address'
        end
      end

      it 'returns nil sender values when from header is malformed' do
        presenter = described_class.new(mail_with_malformed_from)

        expect(presenter.original_sender).to be_nil
        expect(presenter.sender_name).to be_nil
        expect(presenter.notification_email_from_chatwoot?).to be(false)
      end

      it 'falls back to from header when reply_to is malformed' do
        presenter = described_class.new(mail_with_malformed_reply_to)
        expect(presenter.original_sender).to eq('sender@example.com')
      end

      it 'uses parsed X-Original-Sender value when available' do
        presenter = described_class.new(mail_with_original_sender_header)
        expect(presenter.original_sender).to eq('forwarded.sender@example.com')
      end

      it 'falls back to from when X-Original-Sender is invalid' do
        presenter = described_class.new(mail_with_invalid_original_sender_header)
        expect(presenter.original_sender).to eq('sender@example.com')
      end

      it 'matches notification sender emails case-insensitively' do
        mail_with_uppercase_sender = Mail.new do
          from 'Chatwoot <ACCOUNTS@CHATWOOT.COM>'
          to 'Inbox <inbox@example.com>'
          subject :header
          body 'Hi'
        end

        with_modified_env MAILER_SENDER_EMAIL: 'Chatwoot <accounts@chatwoot.com>' do
          presenter = described_class.new(mail_with_uppercase_sender)
          expect(presenter.notification_email_from_chatwoot?).to be(true)
        end
      end
    end
  end
end
