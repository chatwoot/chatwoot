require 'rails_helper'

RSpec.describe DataImports::Csv::ContactWriter do
  let(:account) { create(:account) }

  def write_contact(fields)
    described_class.new(account, fields).perform
  end

  describe 'contact type of imported rows' do
    it 'creates a name-only row as a lead' do
      contact, outcome = write_contact('name' => 'Name Only')

      expect(outcome).to eq('created')
      expect(contact.reload.contact_type).to eq('lead')
    end

    it 'keeps name-only rows visible when crm_v2 resolves leads only' do
      contact, = write_contact('name' => 'Name Only')

      expect(account.contacts.resolved_contacts(use_crm_v2: true)).to include(contact.reload)
    end

    it 'does not change the contact type of an existing contact' do
      existing = create(:contact, account: account, email: 'existing@example.com', contact_type: 'customer')

      contact, outcome = write_contact('email' => 'existing@example.com', 'name' => 'Updated')

      expect(outcome).to eq('updated')
      expect(contact.reload.contact_type).to eq('customer')
      expect(existing.reload.name).to eq('Updated')
    end

    it 'does not promote a row without any identity field' do
      contact, = write_contact('name' => '', 'email' => '')

      expect(contact.reload.contact_type).to eq('visitor')
      expect(account.contacts.resolved_contacts(use_crm_v2: true)).not_to include(contact.reload)
    end
  end
end
