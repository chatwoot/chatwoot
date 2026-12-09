require 'rails_helper'

RSpec.describe Whatsapp::IdentifierSyncService do
  let(:account) { create(:account) }

  describe '#perform' do
    it 'recovers from a concurrent identifier insert inside a caller transaction' do
      channel = create(:channel_twilio_sms, :whatsapp, account: account)
      contact = create(:contact, account: account, name: 'BSUID customer', email: nil, phone_number: nil, identifier: nil)
      contact_inbox = create(:contact_inbox, contact: contact, inbox: channel.inbox, source_id: 'whatsapp:+15550001111')
      other_contact = create(:contact, account: account)
      create(:contact_inbox, contact: other_contact, inbox: channel.inbox, source_id: 'whatsapp:IN.2081978709342942')
      # The concurrent webhook's row is not visible to the existence check, as when it commits just after it.
      allow(channel.inbox).to receive(:contact_inboxes).and_wrap_original do |method|
        method.call.tap { |relation| allow(relation).to receive(:exists?).and_return(false) }
      end

      ActiveRecord::Base.transaction do
        described_class.new(contact_inbox: contact_inbox, contact: contact).perform(source_ids: ['whatsapp:IN.2081978709342942'])
      end

      expect(contact.reload).to be_lead
      expect(channel.inbox.contact_inboxes.find_by!(source_id: 'whatsapp:IN.2081978709342942').contact).to eq(other_contact)
    end

    it 'marks a WhatsApp Cloud BSUID-only visitor as a lead for CRM v2 contact visibility' do
      channel = create(:channel_whatsapp, provider: 'whatsapp_cloud', account: account,
                                          validate_provider_config: false, sync_templates: false)
      contact = create(:contact, account: account, name: 'BSUID customer', email: nil, phone_number: nil, identifier: nil)
      contact_inbox = create(:contact_inbox, contact: contact, inbox: channel.inbox, source_id: 'IN.2081978709342942')

      described_class.new(contact_inbox: contact_inbox, contact: contact).perform(
        source_ids: ['IN.2081978709342942', 'IN.ENT.9081726354']
      )

      expect(contact.reload).to be_lead
      expect(account.contacts.resolved_contacts(use_crm_v2: true)).to include(contact)
    end

    it 'marks a Twilio WhatsApp BSUID-only visitor as a lead' do
      channel = create(:channel_twilio_sms, :whatsapp, account: account)
      contact = create(:contact, account: account, name: 'Twilio BSUID customer', email: nil, phone_number: nil, identifier: nil)
      contact_inbox = create(:contact_inbox, contact: contact, inbox: channel.inbox, source_id: 'whatsapp:IN.2081978709342942')

      described_class.new(contact_inbox: contact_inbox, contact: contact).perform(
        source_ids: ['whatsapp:IN.2081978709342942']
      )

      expect(contact.reload).to be_lead
    end

    it 'does not mark a visitor as a lead for non-BSUID WhatsApp source ids' do
      channel = create(:channel_whatsapp, provider: 'whatsapp_cloud', account: account,
                                          validate_provider_config: false, sync_templates: false)
      contact = create(:contact, account: account, name: 'Phone customer', email: nil, phone_number: nil, identifier: nil)
      contact_inbox = create(:contact_inbox, contact: contact, inbox: channel.inbox, source_id: '919745786257')

      described_class.new(contact_inbox: contact_inbox, contact: contact).perform(
        source_ids: ['919745786257']
      )

      expect(contact.reload).to be_visitor
    end
  end
end
