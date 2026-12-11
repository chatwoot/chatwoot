require 'rails_helper'

RSpec.describe VerifiableAttributes do
  let(:contact) { create(:contact, name: 'Visitor', email: 'visitor@example.com', phone_number: '+919999888877') }

  def verify(attributes)
    contact.assign_verified_attributes(attributes, source: 'jwt')
    contact.save!
    contact.reload
  end

  def verified_attribute_names
    Contact::VERIFIABLE_ATTRIBUTES.select { |attribute| contact.attribute_verified?(attribute) }
  end

  it 'has no verified attributes by default' do
    expect(contact.attribute_verified?(:email)).to be(false)
    expect(contact.verified_attributes).to eq({})
  end

  describe '#assign_verified_attributes' do
    it 'writes the values and records the source of each' do
      verify(identifier: 'user-1', name: 'Priya', email: 'priya@example.com', phone_number: '+919999000011')

      expect(contact).to have_attributes(identifier: 'user-1', name: 'Priya', email: 'priya@example.com', phone_number: '+919999000011')
      expect(verified_attribute_names).to eq(%w[identifier name email phone_number])
      expect(contact.verified_attributes.values.pluck('source')).to all(eq('jwt'))
    end

    it 'marks a value that is already stored' do
      verify(email: 'visitor@example.com')

      expect(verified_attribute_names).to eq(['email'])
    end

    it 'keeps the mark when a verified value is replaced' do
      verify(email: 'priya@example.com')
      verify(email: 'priya.new@example.com')

      expect(contact.email).to eq('priya.new@example.com')
      expect(verified_attribute_names).to eq(['email'])
    end

    it 'stores an email in lower case and marks it' do
      verify(email: 'Priya@Example.com')

      expect(contact.email).to eq('priya@example.com')
      expect(verified_attribute_names).to eq(['email'])
    end

    it 'ignores attributes that cannot be verified' do
      verify(custom_attributes: { plan: 'pro' }, avatar_url: 'https://example.com/avatar.png')

      expect(contact.custom_attributes).to eq({})
      expect(contact.verified_attributes).to eq({})
    end

    it 'ignores blank values' do
      verify(email: '', name: nil)

      expect(contact).to have_attributes(name: 'Visitor', email: 'visitor@example.com')
      expect(contact.verified_attributes).to eq({})
    end

    it 'does not count a mark on a value that was discarded as invalid' do
      contact.assign_verified_attributes({ email: 'not-an-email', name: 'Priya' }, source: 'jwt')
      contact.discard_invalid_attrs
      contact.save!
      contact.reload

      expect(contact.email).to eq('visitor@example.com')
      expect(verified_attribute_names).to eq(['name'])
    end

    it 'rejects a source it does not know' do
      expect { contact.assign_verified_attributes({ email: 'priya@example.com' }, source: 'visitor') }.to raise_error(ArgumentError)
    end
  end

  describe '#identity_verified?' do
    it 'is true when a trusted source verified the identifier' do
      verify(identifier: 'user-1')

      expect(contact.identity_verified?).to be(true)
    end

    it 'is false when only other values are verified' do
      verify(email: 'visitor@example.com')

      expect(contact.identity_verified?).to be(false)
    end

    it 'is false when the identifier changes after it was verified' do
      verify(identifier: 'user-1')
      contact.update!(identifier: 'user-2')

      expect(contact.identity_verified?).to be(false)
    end
  end

  describe '.identifier_holder_has_verified_value?' do
    let(:contacts) { contact.account.contacts }

    it 'is true when the contact that holds the identifier has a verified identifier' do
      verify(identifier: 'user-1')

      expect(contacts.identifier_holder_has_verified_value?('user-1')).to be(true)
    end

    it 'is true when the contact that holds the identifier has only another verified value' do
      verify(identifier: 'user-1', email: 'visitor@example.com')
      contact.update!(identifier: 'crm-9981')

      expect(contacts.identifier_holder_has_verified_value?('crm-9981')).to be(true)
    end

    it 'is false when the contact that holds the identifier has no verified value' do
      contact.update!(identifier: 'user-1')

      expect(contacts.identifier_holder_has_verified_value?('user-1')).to be(false)
    end

    it 'is false when no contact holds the identifier' do
      verify(identifier: 'user-1')

      expect(contacts.identifier_holder_has_verified_value?('user-2')).to be(false)
    end

    it 'is false for a blank identifier' do
      verify(identifier: 'user-1')

      expect(contacts.identifier_holder_has_verified_value?(nil)).to be(false)
      expect(contacts.identifier_holder_has_verified_value?('')).to be(false)
    end

    it 'only looks at the contacts it is called on' do
      verify(identifier: 'user-1')

      expect(create(:account).contacts.identifier_holder_has_verified_value?('user-1')).to be(false)
    end
  end

  describe '#any_attribute_verified?' do
    it 'is false when no value is verified' do
      expect(contact.any_attribute_verified?).to be(false)
    end

    it 'is true when any value is verified' do
      verify(phone_number: '+919999888877')

      expect(contact.any_attribute_verified?).to be(true)
    end

    it 'is false when every verified value changed after it was verified' do
      verify(email: 'visitor@example.com')
      contact.update!(email: 'someone.else@example.com')

      expect(contact.any_attribute_verified?).to be(false)
    end
  end

  describe '#clear_verified_sessions' do
    let!(:first_session) { create(:contact_inbox, contact: contact, inbox: create(:inbox, account: contact.account), hmac_verified: true) }
    let!(:second_session) { create(:contact_inbox, contact: contact, inbox: create(:inbox, account: contact.account), hmac_verified: true) }
    let!(:other_contact_session) { create(:contact_inbox, inbox: create(:inbox, account: contact.account), hmac_verified: true) }

    it 'clears the verified flag of the contact sessions in every inbox' do
      contact.clear_verified_sessions

      expect(first_session.reload.hmac_verified).to be(false)
      expect(second_session.reload.hmac_verified).to be(false)
      expect(other_contact_session.reload.hmac_verified).to be(true)
    end

    it 'keeps the verified flag of the kept session' do
      contact.clear_verified_sessions(keep: first_session)

      expect(first_session.reload.hmac_verified).to be(true)
      expect(second_session.reload.hmac_verified).to be(false)
    end
  end

  describe 'what a trusted write changes' do
    it 'changes the marks when a stored value is verified for the first time' do
      contact.assign_verified_attributes({ email: 'visitor@example.com' }, source: 'jwt')

      expect(contact.changed).to eq(['verified_attributes'])
    end

    it 'changes nothing when the same value is verified again' do
      verify(email: 'visitor@example.com')
      contact.assign_verified_attributes({ email: 'visitor@example.com' }, source: 'jwt')

      expect(contact.changed?).to be(false)
    end
  end

  describe 'a write without a trusted source' do
    before { verify(name: 'Priya', email: 'priya@example.com') }

    it 'stops counting the mark of a value it changes and keeps the others' do
      contact.update!(email: 'someone.else@example.com')

      expect(verified_attribute_names).to eq(['name'])
    end

    it 'stops counting the mark when the write skips callbacks' do
      contact.update_columns(email: 'someone.else@example.com') # rubocop:disable Rails/SkipsModelValidations

      expect(verified_attribute_names).to eq(['name'])
    end

    it 'keeps the mark when the value stays the same' do
      contact.update!(email: 'priya@example.com', name: 'Priya')

      expect(verified_attribute_names).to eq(%w[name email])
    end

    it 'keeps the mark when an email differs only in case' do
      contact.update!(email: 'PRIYA@example.com')

      expect(contact.reload.email).to eq('priya@example.com')
      expect(verified_attribute_names).to eq(%w[name email])
    end

    it 'keeps the marks when another attribute changes' do
      contact.update!(custom_attributes: { plan: 'pro' })

      expect(verified_attribute_names).to eq(%w[name email])
    end
  end
end
