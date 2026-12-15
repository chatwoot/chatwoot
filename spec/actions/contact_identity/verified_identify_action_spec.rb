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

  context 'when a contact keeps a verified value but its identifier is no longer verified' do
    # A token identified this contact. Then an agent or an integration changed its identifier, so the identifier mark stopped counting.
    def create_edited_contact(values, identifier:)
      edited_contact = create_verified_contact(values.merge(identifier: 'user-1'))
      edited_contact.update!(identifier: identifier)
      create(:conversation, account: account, inbox: inbox, contact: edited_contact)
      edited_contact
    end

    def expect_joined(survivor, attribute)
      expect(Contact.exists?(contact.id)).to be(false)
      expect(survivor.reload.identifier).to eq('user-1')
      expect(verified_attribute_names(survivor)).to include('identifier', attribute)
      expect(survivor.conversations.count).to eq(1)
      expect(contact_inbox.reload).to have_attributes(contact_id: survivor.id, hmac_verified: true)
    end

    it 'joins the contact with a verified email and a blank identifier' do
      edited_contact = create_edited_contact({ email: 'priya@example.com' }, identifier: nil)

      result = identify(claims)

      expect(result).to eq(edited_contact)
      expect_joined(edited_contact, 'email')
      expect(edited_contact.email).to eq('priya@example.com')
      expect(account.contacts.count).to eq(1)
    end

    it 'replaces an identifier that is not verified when it joins the contact with a verified email' do
      edited_contact = create_edited_contact({ email: 'priya@example.com' }, identifier: 'crm-9981')

      result = identify(claims)

      expect(result).to eq(edited_contact)
      expect_joined(edited_contact, 'email')
      expect(account.contacts.where(identifier: 'crm-9981')).to be_empty
    end

    it 'merges the contact with a verified email into the contact that holds the identifier' do
      edited_contact = create_edited_contact({ email: 'priya@example.com' }, identifier: 'crm-9981')
      contact.update!(identifier: 'user-1')

      result = identify(claims)

      expect(result).to eq(contact)
      expect(Contact.exists?(edited_contact.id)).to be(false)
      expect(contact.reload).to have_attributes(identifier: 'user-1', email: 'priya@example.com')
      expect(verified_attribute_names(contact)).to include('identifier', 'email')
      expect(contact.conversations.count).to eq(1)
    end

    it 'joins the contact with a verified phone number even when it has another email' do
      edited_contact = create_edited_contact({ phone_number: '+919999888877', email: 'priya.old@example.com' }, identifier: nil)

      result = identify(claims)

      expect(result).to eq(edited_contact)
      expect_joined(edited_contact, 'phone_number')
      expect(edited_contact).to have_attributes(email: 'priya@example.com', phone_number: '+919999888877')
      expect(account.contacts.count).to eq(1)
    end

    it 'replaces an identifier that is not verified when it joins the contact with a verified phone number' do
      edited_contact = create_edited_contact({ phone_number: '+919999888877' }, identifier: 'crm-9981')

      result = identify(claims)

      expect(result).to eq(edited_contact)
      expect_joined(edited_contact, 'phone_number')
    end

    it 'merges the contact with a verified phone number into the contact that holds the identifier' do
      edited_contact = create_edited_contact({ phone_number: '+919999888877', email: 'priya.old@example.com' }, identifier: 'crm-9981')
      contact.update!(identifier: 'user-1')

      result = identify(claims)

      expect(result).to eq(contact)
      expect(Contact.exists?(edited_contact.id)).to be(false)
      expect(contact.reload).to have_attributes(email: 'priya@example.com', phone_number: '+919999888877')
      expect(verified_attribute_names(contact)).to include('identifier', 'phone_number')
    end

    it 'lets a token for another identifier that signs the same email take the contact' do
      edited_contact = create_verified_contact(identifier: 'user-7', email: 'priya@example.com')
      edited_contact.update!(identifier: nil)

      result = identify(claims)

      expect(result).to eq(edited_contact)
      expect(edited_contact.reload.identifier).to eq('user-1')
      expect(verified_attribute_names(edited_contact)).to include('identifier', 'email')
    end

    it 'joins the contact a session is on after the session moved to a new contact' do
      edited_contact = create_edited_contact({ email: 'priya@example.com' }, identifier: 'crm-9981')
      old_session = create_session(edited_contact, verified: true)
      moved_session = create_session(create(:contact, account: account))

      result = identify(claims, session: moved_session)

      expect(result).to eq(edited_contact)
      expect(edited_contact.reload.identifier).to eq('user-1')
      expect(moved_session.reload).to have_attributes(contact_id: edited_contact.id, hmac_verified: true)
      expect(old_session.reload).to have_attributes(contact_id: edited_contact.id, hmac_verified: false)
    end

    context 'with the sessions of both contacts' do
      it 'verifies only the session that sent the token' do
        edited_contact = create_edited_contact({ email: 'priya@example.com' }, identifier: nil)
        edited_session = create_session(edited_contact, verified: true)
        other_session = create_session(contact, verified: true)

        identify(claims)

        expect(contact_inbox.reload).to have_attributes(contact_id: edited_contact.id, hmac_verified: true)
        expect(edited_session.reload).to have_attributes(contact_id: edited_contact.id, hmac_verified: false)
        expect(other_session.reload).to have_attributes(contact_id: edited_contact.id, hmac_verified: false)
      end

      it 'keeps the sessions of a token identified holder and clears the sessions of the joined contact' do
        edited_contact = create_edited_contact({ email: 'priya@example.com' }, identifier: 'crm-9981')
        edited_session = create_session(edited_contact, verified: true)
        holder = create_verified_contact(identifier: 'user-1')
        holder_session = create_session(holder, verified: true)

        identify(claims)

        expect(contact_inbox.reload).to have_attributes(contact_id: holder.id, hmac_verified: true)
        expect(holder_session.reload.hmac_verified).to be(true)
        expect(edited_session.reload).to have_attributes(contact_id: holder.id, hmac_verified: false)
      end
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

  context 'when two proofs for one identifier arrive at once' do
    # Each proof runs on its own connection and must see the committed setup.
    self.use_transactional_tests = false

    after do
      perform_enqueued_jobs(only: ActiveRecord::DestroyAssociationAsyncJob) do
        account.contacts.destroy_all
        account.inboxes.destroy_all
        account.destroy!
      end
      # Creating an inbox writes an audit, and other specs count them.
      Audited::Audit.where(associated: account).delete_all
    end

    def start_proof(session, values)
      action = described_class.new(contact_inbox: ContactInbox.find(session.id), source: 'jwt', identifier: 'user-1', **values)
      yield action if block_given?
      Thread.new { ActiveRecord::Base.connection_pool.with_connection { action.perform } }
    end

    def waiting_for_identity_lock?
      ActiveRecord::Base.connection.select_value("SELECT COUNT(*) FROM pg_locks WHERE locktype = 'advisory' AND NOT granted").positive?
    end

    # The first proof stops before it writes. The second one starts then, and either waits for the lock or finishes.
    def identify_at_once(first_session, second_session)
      reached = Queue.new
      continue = Queue.new
      first = start_proof(first_session, name: 'Priya') do |action|
        allow(action).to receive(:resolve_clashes).and_wrap_original do |original|
          reached << true
          continue.pop(timeout: 10)
          original.call
        end
      end
      reached.pop(timeout: 10)
      second = start_proof(second_session, email: 'priya@example.com')
      Timeout.timeout(10) { sleep 0.01 until waiting_for_identity_lock? || !second.alive? }
      continue << true
      [first, second].each(&:value)
    end

    def expect_both_verified(holder, first_session, second_session)
      expect([first_session, second_session].map { |session| session.reload.contact_id }).to eq([holder.id, holder.id])
      expect([first_session, second_session].map(&:hmac_verified)).to eq([true, true])
      expect(verified_attribute_names(holder.reload)).to eq(%w[identifier name email])
    end

    it 'keeps both sessions and both marks when the sessions share the contact' do
      holder = create(:contact, account: account, identifier: 'user-1')
      older_session = create_session(holder, verified: true)
      sessions = [create_session(holder), create_session(holder)]

      identify_at_once(*sessions)

      expect_both_verified(holder, *sessions)
      expect(older_session.reload.hmac_verified).to be(false)
    end

    it 'keeps both sessions and both marks when each session has its own contact' do
      holder = create(:contact, account: account, identifier: 'user-1')
      older_session = create_session(holder, verified: true)
      sessions = Array.new(2) { create_session(create(:contact, account: account)) }

      identify_at_once(*sessions)

      expect_both_verified(holder, *sessions)
      expect(older_session.reload.hmac_verified).to be(false)
    end

    it 'joins one contact when no contact holds the identifier yet' do
      sessions = Array.new(2) { create_session(create(:contact, account: account)) }

      identify_at_once(*sessions)

      expect_both_verified(account.contacts.find_by!(identifier: 'user-1'), *sessions)
    end
  end
end
