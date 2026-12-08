require 'rails_helper'

RSpec.describe ContactIdentity::VerifiedIdentifyAction do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:contact) { create(:contact, account: account) }
  let(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: inbox) }
  let(:claims) { { identifier: 'user-1', name: 'Priya', email: 'priya@example.com', phone_number: '+919999888877' } }

  def identify(values, session: contact_inbox, source: 'jwt')
    described_class.new(contact_inbox: session, source: source, **values).perform
  end

  def verified_attribute_names(contact)
    Contact::VERIFIABLE_ATTRIBUTES.select { |attribute| contact.attribute_verified?(attribute) }
  end

  def create_verified_contact(values)
    verified_contact = create(:contact, account: account)
    verified_contact.assign_verified_attributes(values, source: 'jwt')
    verified_contact.save!
    verified_contact
  end

  def create_session(session_contact, verified: false)
    create(:contact_inbox, contact: session_contact, inbox: create(:inbox, account: account), hmac_verified: verified)
  end

  before { allow(Rails.logger).to receive(:info) }

  context 'with a first proof on a fresh contact' do
    it 'writes the values, marks each one and verifies the session' do
      result = identify(claims)

      expect(result).to eq(contact)
      expect(contact.reload).to have_attributes(identifier: 'user-1', name: 'Priya', email: 'priya@example.com', phone_number: '+919999888877')
      expect(verified_attribute_names(contact)).to contain_exactly('identifier', 'name', 'email', 'phone_number')
      expect(contact_inbox.reload.hmac_verified).to be(true)
    end

    it 'stores the email in the form the contact normalises it to' do
      identify(claims.merge(email: 'Priya@Example.com'))

      expect(contact.reload.email).to eq('priya@example.com')
      expect(contact.attribute_verified?(:email)).to be(true)
    end
  end

  it 'does not store the contact again for a repeated proof' do
    identify(claims)
    allow(Rails.configuration.dispatcher).to receive(:dispatch).and_call_original

    expect { identify(claims) }.not_to(change { contact.reload.updated_at })
    expect(Rails.configuration.dispatcher).not_to have_received(:dispatch).with(Events::Types::CONTACT_UPDATED, any_args)
  end

  context 'when a claim fails the contact validations' do
    it 'drops the invalid email and the overlong name and writes the other claims' do
      identify(claims.merge(email: 'not-an-email', name: 'a' * 256))

      expect(contact.reload).to have_attributes(identifier: 'user-1', email: nil, phone_number: '+919999888877')
      expect(contact.name).not_to eq('a' * 256)
      expect(verified_attribute_names(contact)).to contain_exactly('identifier', 'phone_number')
      expect(Rails.logger).to have_received(:info).with(/Dropped email claim for contact #{contact.id}/)
      expect(Rails.logger).to have_received(:info).with(/Dropped name claim for contact #{contact.id}/)
    end

    it 'keeps the verified value and its mark' do
      identify(claims)
      marks = contact.reload.verified_attributes

      identify(claims.merge(email: 'not-an-email', phone_number: '12345'))

      expect(contact.reload).to have_attributes(email: 'priya@example.com', phone_number: '+919999888877', verified_attributes: marks)
    end
  end

  context 'with a bad identifier' do
    def expect_nothing_written
      expect(contact.reload).to have_attributes(identifier: nil, name: contact.name, email: nil, verified_attributes: {})
      expect(contact_inbox.reload.hmac_verified).to be(false)
    end

    it 'raises for a blank identifier' do
      expect { identify(claims.merge(identifier: '')) }.to raise_error(ActiveRecord::RecordInvalid, /Identifier can't be blank/)

      expect_nothing_written
    end

    it 'raises for an identifier that fails the contact validations' do
      expect { identify(claims.merge(identifier: 'i' * 256)) }.to raise_error(ActiveRecord::RecordInvalid, /Identifier is too long/)

      expect_nothing_written
    end
  end

  it 'raises when the contact has another identifier' do
    contact.update!(identifier: 'user-0')

    expect { identify(claims) }.to raise_error(ArgumentError)
    expect(contact.reload.identifier).to eq('user-0')
  end

  it 'raises for an unknown source and writes nothing' do
    expect { identify(claims, source: 'visitor') }.to raise_error(ArgumentError, /Unknown verification source/)

    expect(contact.reload).to have_attributes(identifier: nil, verified_attributes: {})
    expect(contact_inbox.reload.hmac_verified).to be(false)
  end

  context 'when another contact holds the identifier' do
    it 'merges the session contact into the holder' do
      holder = create(:contact, account: account, identifier: 'user-1')

      result = identify(claims)

      expect(result).to eq(holder)
      expect(Contact.exists?(contact.id)).to be(false)
      expect(verified_attribute_names(holder.reload)).to contain_exactly('identifier', 'name', 'email', 'phone_number')
      expect(contact_inbox.reload).to have_attributes(contact_id: holder.id, hmac_verified: true)
    end

    it 'keeps the session verified when the merge into a token identified holder clears it' do
      holder = create_verified_contact(identifier: 'user-1')
      verified_session = create_session(contact, verified: true)

      identify(claims, session: verified_session)

      expect(verified_session.reload).to have_attributes(contact_id: holder.id, hmac_verified: true)
    end
  end

  context 'when another contact holds the claimed email' do
    it 'leaves a verified email with that contact' do
      other_contact = create_verified_contact(identifier: 'user-9', email: 'priya@example.com')

      identify(claims)

      expect(contact.reload.email).to be_nil
      expect(verified_attribute_names(contact)).to contain_exactly('identifier', 'name', 'phone_number')
      expect(other_contact.reload.email).to eq('priya@example.com')
      expect(Rails.logger).to have_received(:info).with(/Skipped email claim for contact #{contact.id}: contact #{other_contact.id} holds it/)
    end

    it 'moves an unverified email from a contact with an identifier' do
      other_contact = create(:contact, account: account, identifier: 'user-9', email: 'priya@example.com')

      identify(claims)

      expect(contact.reload.email).to eq('priya@example.com')
      expect(contact.attribute_verified?(:email)).to be(true)
      expect(other_contact.reload).to have_attributes(identifier: 'user-9', email: nil)
      expect(Rails.logger).to have_received(:info).with(/Moved email from contact #{other_contact.id} to contact #{contact.id}/)
    end

    it 'merges into the email contact when no contact holds the identifier' do
      email_contact = create(:contact, account: account, email: 'priya@example.com')

      result = identify(claims)

      expect(result).to eq(email_contact)
      expect(Contact.exists?(contact.id)).to be(false)
      expect(verified_attribute_names(email_contact.reload)).to contain_exactly('identifier', 'name', 'email', 'phone_number')
      expect(contact_inbox.reload).to have_attributes(contact_id: email_contact.id, hmac_verified: true)
    end

    it 'merges the email contact into the contact that holds the identifier' do
      contact.update!(identifier: 'user-1')
      email_contact = create(:contact, account: account, email: 'priya@example.com')

      result = identify(claims)

      expect(result).to eq(contact)
      expect(Contact.exists?(email_contact.id)).to be(false)
      expect(contact.reload.email).to eq('priya@example.com')
      expect(contact.attribute_verified?(:email)).to be(true)
    end
  end

  context 'when another contact holds the claimed phone number' do
    it 'leaves a verified phone number with that contact' do
      other_contact = create_verified_contact(identifier: 'user-9', phone_number: '+919999888877')

      identify(claims)

      expect(contact.reload.phone_number).to be_nil
      expect(other_contact.reload.phone_number).to eq('+919999888877')
      expect(Rails.logger).to have_received(:info).with(/Skipped phone_number claim for contact #{contact.id}: contact #{other_contact.id} holds it/)
    end

    it 'moves an unverified phone number from a contact with an identifier' do
      other_contact = create(:contact, account: account, identifier: 'user-9', phone_number: '+919999888877')

      identify(claims)

      expect(contact.reload.phone_number).to eq('+919999888877')
      expect(contact.attribute_verified?(:phone_number)).to be(true)
      expect(other_contact.reload.phone_number).to be_nil
      expect(Rails.logger).to have_received(:info).with(/Moved phone_number from contact #{other_contact.id} to contact #{contact.id}/)
    end

    it 'merges into the phone contact when it has no email and no contact holds the identifier' do
      phone_contact = create(:contact, account: account, phone_number: '+919999888877')

      result = identify(claims)

      expect(result).to eq(phone_contact)
      expect(Contact.exists?(contact.id)).to be(false)
      expect(verified_attribute_names(phone_contact.reload)).to contain_exactly('identifier', 'name', 'email', 'phone_number')
    end

    it 'merges the phone contact into the contact that holds the identifier' do
      contact.update!(identifier: 'user-1')
      phone_contact = create(:contact, account: account, phone_number: '+919999888877')

      result = identify(claims)

      expect(result).to eq(contact)
      expect(Contact.exists?(phone_contact.id)).to be(false)
      expect(contact.reload.phone_number).to eq('+919999888877')
    end

    it 'leaves the number with a contact that has an email other than the claimed one' do
      phone_contact = create(:contact, account: account, phone_number: '+919999888877', email: 'someone.else@example.com')

      identify(claims)

      expect(contact.reload).to have_attributes(email: 'priya@example.com', phone_number: nil)
      expect(phone_contact.reload).to have_attributes(phone_number: '+919999888877', email: 'someone.else@example.com')
      expect(Rails.logger).to have_received(:info)
        .with(/Skipped phone_number claim for contact #{contact.id}: contact #{phone_contact.id} holds it with another email/)
    end

    it 'compares the claimed email when a verified holder keeps that email' do
      create_verified_contact(identifier: 'user-9', email: 'priya@example.com')
      phone_contact = create(:contact, account: account, phone_number: '+919999888877', email: 'someone.else@example.com')

      result = identify(claims)

      expect(result).to eq(contact)
      expect(contact.reload).to have_attributes(identifier: 'user-1', email: nil, phone_number: nil)
      expect(phone_contact.reload).to have_attributes(identifier: nil, phone_number: '+919999888877')
    end

    it 'compares the current email of the contact when the proof has no email' do
      contact.update!(email: 'priya@example.com')
      phone_contact = create(:contact, account: account, phone_number: '+919999888877', email: 'someone.else@example.com')

      identify(claims.except(:email))

      expect(contact.reload.phone_number).to be_nil
      expect(phone_contact.reload.phone_number).to eq('+919999888877')
    end

    it 'merges when the proof has no email and the contact has none' do
      phone_contact = create(:contact, account: account, phone_number: '+919999888877', email: 'someone.else@example.com')

      result = identify(claims.except(:email))

      expect(result).to eq(phone_contact)
      expect(Contact.exists?(contact.id)).to be(false)
      expect(phone_contact.reload).to have_attributes(identifier: 'user-1', email: 'someone.else@example.com', phone_number: '+919999888877')
    end
  end

  context 'with ordinary values' do
    it 'deep merges custom attributes without marking them' do
      contact.update!(custom_attributes: { plan: 'free', limits: { seats: 3, storage: 10 } })

      identify(claims.merge(custom_attributes: { plan: 'pro', limits: { seats: 5 } }))

      expect(contact.reload.custom_attributes).to eq('plan' => 'pro', 'limits' => { 'seats' => 5, 'storage' => 10 })
      expect(contact.verified_attributes.keys).to contain_exactly('identifier', 'name', 'email', 'phone_number')
    end

    it 'queues the avatar job for a valid URL when the contact has no avatar' do
      allow(Avatar::AvatarFromUrlJob).to receive(:perform_later)

      identify(claims.merge(avatar_url: 'https://example.com/avatar.png'))

      expect(Avatar::AvatarFromUrlJob).to have_received(:perform_later).with(contact, 'https://example.com/avatar.png').once
    end

    it 'does not queue the avatar job for an invalid URL' do
      allow(Avatar::AvatarFromUrlJob).to receive(:perform_later)

      identify(claims.merge(avatar_url: 'not a url'))

      expect(Avatar::AvatarFromUrlJob).not_to have_received(:perform_later)
    end

    it 'does not queue the avatar job when the contact has an avatar' do
      contact_with_avatar = create(:contact, :with_avatar, account: account)
      allow(Avatar::AvatarFromUrlJob).to receive(:perform_later)

      identify(claims.merge(avatar_url: 'https://example.com/avatar.png'), session: create_session(contact_with_avatar))

      expect(Avatar::AvatarFromUrlJob).not_to have_received(:perform_later)
    end
  end

  context 'with the sessions of the contact' do
    it 'clears the other verified sessions in every inbox on the first proof' do
      contact.update!(identifier: 'user-1')
      widget_session = create_session(contact, verified: true)
      api_inbox = create(:inbox, account: account, channel: create(:channel_api, account: account))
      api_session = create(:contact_inbox, contact: contact, inbox: api_inbox, hmac_verified: true)

      identify(claims)

      expect(widget_session.reload.hmac_verified).to be(false)
      expect(api_session.reload.hmac_verified).to be(false)
      expect(contact_inbox.reload.hmac_verified).to be(true)
    end

    it 'keeps the first session verified when a later proof comes from a second session' do
      identify(claims)
      second_session = create_session(create(:contact, account: account))

      identify(claims, session: second_session)

      expect(contact_inbox.reload.hmac_verified).to be(true)
      expect(second_session.reload).to have_attributes(contact_id: contact.id, hmac_verified: true)
    end
  end

  context 'when a write fails' do
    it 'rolls back the merge and leaves the session unverified' do
      holder = create(:contact, account: account, identifier: 'user-1')
      phone_holder = create(:contact, account: account, identifier: 'user-9', phone_number: '+919999888877')
      phone_holder.email = 'not-an-email'
      phone_holder.save!(validate: false)

      expect { identify(claims) }.to raise_error(ActiveRecord::RecordInvalid)

      expect(Contact.exists?(contact.id)).to be(true)
      expect(contact_inbox.reload).to have_attributes(contact_id: contact.id, hmac_verified: false)
      expect(holder.reload.verified_attributes).to eq({})
    end
  end
end
