require 'rails_helper'

describe ContactInboxWithContactBuilder do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:contact) { create(:contact, email: 'xyc@example.com', phone_number: '+23423424123', account: account, identifier: '123') }
  let(:existing_contact_inbox) { create(:contact_inbox, contact: contact, inbox: inbox) }

  describe '#perform' do
    it 'doesnot create contact if it already exist with source id' do
      contact_inbox = described_class.new(
        source_id: existing_contact_inbox.source_id,
        inbox: inbox,
        contact_attributes: {
          name: 'Contact',
          phone_number: '+1234567890',
          email: 'testemail@example.com'
        }
      ).perform

      expect(contact_inbox.contact.id).to be(contact.id)
    end

    it 'creates contact if contact doesnot exist with source id' do
      contact_inbox = described_class.new(
        source_id: '123456',
        inbox: inbox,
        contact_attributes: {
          name: 'Contact',
          phone_number: '+1234567890',
          email: 'testemail@example.com',
          custom_attributes: { test: 'test' }
        }
      ).perform

      expect(contact_inbox.contact.id).not_to eq(contact.id)
      expect(contact_inbox.contact.name).to eq('Contact')
      expect(contact_inbox.contact.custom_attributes).to eq({ 'test' => 'test' })
      expect(contact_inbox.inbox_id).to eq(inbox.id)
    end

    it 'truncates long contact names before creating the contact' do
      long_name = 'a' * 300

      contact_inbox = described_class.new(
        source_id: '123456',
        inbox: inbox,
        contact_attributes: {
          name: long_name,
          email: 'testemail@example.com'
        }
      ).perform

      expect(contact_inbox.contact.name).to eq(long_name.first(ApplicationRecord::MAX_STRING_COLUMN_LENGTH))
    end

    it 'doesnot create contact if it already exist with identifier' do
      contact_inbox = described_class.new(
        source_id: '123456',
        inbox: inbox,
        contact_attributes: {
          name: 'Contact',
          identifier: contact.identifier,
          phone_number: contact.phone_number,
          email: 'testemail@example.com'
        }
      ).perform

      expect(contact_inbox.contact.id).to be(contact.id)
    end

    it 'doesnot create contact if it already exist with email' do
      contact_inbox = described_class.new(
        source_id: '123456',
        inbox: inbox,
        contact_attributes: {
          name: 'Contact',
          phone_number: '+1234567890',
          email: contact.email
        }
      ).perform

      expect(contact_inbox.contact.id).to be(contact.id)
    end

    it 'doesnot create contact when an uppercase email is passed for an already existing contact email' do
      contact_inbox = described_class.new(
        source_id: '123456',
        inbox: inbox,
        contact_attributes: {
          name: 'Contact',
          phone_number: '+1234567890',
          email: contact.email.upcase
        }
      ).perform

      expect(contact_inbox.contact.id).to be(contact.id)
    end

    it 'doesnot create contact if it already exist with phone number' do
      contact_inbox = described_class.new(
        source_id: '123456',
        inbox: inbox,
        contact_attributes: {
          name: 'Contact',
          phone_number: contact.phone_number,
          email: 'testemail@example.com'
        }
      ).perform

      expect(contact_inbox.contact.id).to be(contact.id)
    end

    context 'when only identifier matches are allowed for identified contacts' do
      it 'creates a new contact without the email when the email belongs to an identified contact' do
        contact_inbox = described_class.new(
          source_id: '123456',
          inbox: inbox,
          contact_attributes: { name: 'Visitor', email: contact.email, phone_number: '+1234567890' },
          only_match_identified_contacts_by_identifier: true
        ).perform

        expect(contact_inbox.contact.id).not_to eq(contact.id)
        expect(contact_inbox.contact.email).to be_nil
        expect(contact_inbox.contact.phone_number).to eq('+1234567890')
        expect(contact_inbox.contact.name).to eq('Visitor')
      end

      it 'creates a new contact without the phone number when it belongs to an identified contact' do
        contact_inbox = described_class.new(
          source_id: '123456',
          inbox: inbox,
          contact_attributes: { name: 'Visitor', email: 'visitor@example.com', phone_number: contact.phone_number },
          only_match_identified_contacts_by_identifier: true
        ).perform

        expect(contact_inbox.contact.id).not_to eq(contact.id)
        expect(contact_inbox.contact.email).to eq('visitor@example.com')
        expect(contact_inbox.contact.phone_number).to be_nil
      end

      it 'uses the identified contact when the identifier matches' do
        contact_inbox = described_class.new(
          source_id: '123456',
          inbox: inbox,
          contact_attributes: { identifier: contact.identifier, email: contact.email },
          only_match_identified_contacts_by_identifier: true
        ).perform

        expect(contact_inbox.contact.id).to eq(contact.id)
      end

      it 'uses a contact without an identifier that has the same email' do
        email_contact = create(:contact, account: account, email: 'visitor@example.com')

        contact_inbox = described_class.new(
          source_id: '123456',
          inbox: inbox,
          contact_attributes: { email: 'visitor@example.com', phone_number: contact.phone_number },
          only_match_identified_contacts_by_identifier: true
        ).perform

        expect(contact_inbox.contact.id).to eq(email_contact.id)
      end
    end

    it 'reuses contact if it exists with the same source_id in a Facebook inbox when creating for Instagram inbox' do
      instagram_source_id = '123456789'

      # Create a Facebook page inbox with a contact using the same source_id
      facebook_inbox = create(:inbox, channel_type: 'Channel::FacebookPage', account: account)
      facebook_contact = create(:contact, account: account)
      facebook_contact_inbox = create(:contact_inbox, contact: facebook_contact, inbox: facebook_inbox, source_id: instagram_source_id)

      # Create an Instagram inbox
      instagram_inbox = create(:inbox, channel_type: 'Channel::Instagram', account: account)

      # Try to create a contact inbox with same source_id for Instagram
      contact_inbox = described_class.new(
        source_id: instagram_source_id,
        inbox: instagram_inbox,
        contact_attributes: {
          name: 'Instagram User',
          email: 'instagram_user@example.com'
        }
      ).perform

      # Should reuse the existing contact from Facebook
      expect(contact_inbox.contact.id).to eq(facebook_contact.id)
      # Make sure the contact inbox is not the same as the Facebook contact inbox
      expect(contact_inbox.id).not_to eq(facebook_contact_inbox.id)
      expect(contact_inbox.inbox_id).to eq(instagram_inbox.id)
    end
  end
end
