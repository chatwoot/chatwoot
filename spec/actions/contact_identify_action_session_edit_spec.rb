require 'rails_helper'

# Checks one rule:
#
#   A session that did not pass identity validation does not change who a contact is, or where its email goes,
#   once another session of the contact is verified.
#
# The rule has three parts. Such a session does not write the contact's identifier or email, does not fill them
# when it joins the contact, and does not merge the contact into another one. Everything else works as before.
describe ContactIdentifyAction do
  let(:account) { create(:account) }
  # A web widget inbox that does not require identity validation
  let(:inbox) { create(:inbox, account: account) }
  let!(:owner) do
    create(:contact, account: account, identifier: 'customer-1', name: 'Customer', email: 'customer@test.com', phone_number: '+14155550100')
  end

  def identify(contact, session, params)
    described_class.new(contact: contact, contact_inbox: session, params: params).perform
  end

  # Each detail a session can send, the value the contact holds after the write, and whether the rule locks it
  writes = {
    identifier: ['visitor-1', 'visitor-1', true],
    email: ['visitor@test.com', 'visitor@test.com', true],
    name: ['Visitor', 'Visitor', false],
    phone_number: ['+14155550101', '+14155550101', false],
    custom_attributes: [{ plan: 'free' }, { 'plan' => 'free' }, false],
    additional_attributes: [{ city: 'Pune' }, { 'city' => 'Pune' }, false]
  }

  describe 'a write from a session that belongs to the contact' do
    [true, false].product([true, false]).each do |session_verified, another_verified|
      writes.each do |attribute, (value, stored_value, lockable)|
        locked = lockable && another_verified && !session_verified

        it "#{locked ? 'keeps' : 'changes'} #{attribute} when session verified is #{session_verified} " \
           "and another session verified is #{another_verified}" do
          session = create(:contact_inbox, contact: owner, inbox: inbox, hmac_verified: session_verified)
          create(:contact_inbox, contact: owner, inbox: inbox, hmac_verified: another_verified)
          original_value = owner[attribute]

          identify(owner, session, { attribute => value })

          expect(owner.reload[attribute]).to eq(locked ? original_value : stored_value)
        end
      end
    end

    it 'keeps the email when the verified session is on another inbox' do
      session = create(:contact_inbox, contact: owner, inbox: inbox)
      create(:contact_inbox, contact: owner, inbox: create(:channel_api, account: account).inbox, hmac_verified: true)

      identify(owner, session, { email: 'visitor@test.com' })

      expect(owner.reload.email).to eq 'customer@test.com'
    end

    it 'keeps a blank email blank' do
      owner.update!(email: nil)
      session = create(:contact_inbox, contact: owner, inbox: inbox)
      create(:contact_inbox, contact: owner, inbox: inbox, hmac_verified: true)

      identify(owner, session, { email: 'visitor@test.com' })

      expect(owner.reload.email).to be_nil
    end
  end

  describe 'a visitor who joins the contact' do
    let!(:visitor) { create(:contact, account: account, custom_attributes: { 'seat' => '12A' }) }
    let!(:session) { create(:contact_inbox, contact: visitor, inbox: inbox) }

    {
      email: { email: 'customer@test.com' },
      phone_number: { phone_number: '+14155550100' },
      identifier: { identifier: 'customer-1' }
    }.each do |route, matching_detail|
      it "joins by #{route} and adds its other details" do
        create(:contact_inbox, contact: owner, inbox: inbox, hmac_verified: true)

        result = identify(visitor, session, matching_detail.merge(name: 'Typed name'))

        expect(result.id).to eq owner.id
        expect(session.reload.contact_id).to eq owner.id
        expect(owner.reload).to have_attributes(identifier: 'customer-1', email: 'customer@test.com', name: 'Typed name',
                                                custom_attributes: { 'seat' => '12A' })
      end
    end

    [true, false].each do |owner_verified|
      it "#{owner_verified ? 'does not fill' : 'fills'} a blank email when a session of the contact verified is #{owner_verified}" do
        owner.update!(email: nil)
        visitor.update!(email: 'visitor@test.com')
        create(:contact_inbox, contact: owner, inbox: inbox, hmac_verified: owner_verified)

        identify(visitor, session, { phone_number: '+14155550100' })

        expect(session.reload.contact_id).to eq owner.id
        expect(owner.reload.email).to eq(owner_verified ? nil : 'visitor@test.com')
      end
    end

    it 'fills a blank email when the joining session is verified' do
      owner.update!(email: nil)
      visitor.update!(email: 'visitor@test.com')
      session.update!(hmac_verified: true)

      identify(visitor, session, { identifier: 'customer-1' })

      expect(owner.reload.email).to eq 'visitor@test.com'
    end

    it 'does not merge the contact into another one in the same request' do
      create(:contact_inbox, contact: owner, inbox: inbox, hmac_verified: true)
      other = create(:contact, account: account, phone_number: '+14155550103')

      result = identify(visitor, session, { email: 'customer@test.com', phone_number: '+14155550103' })

      expect(result.id).to eq owner.id
      expect(owner.reload.phone_number).to eq '+14155550100'
      expect(other.reload.phone_number).to eq '+14155550103'
    end
  end

  describe 'a session that belongs to the contact and matches another contact' do
    {
      email: 'other@test.com',
      phone_number: '+14155550103',
      identifier: 'customer-2'
    }.each do |route, value|
      context "when it matches by #{route}" do
        let!(:other) { create(:contact, { route => value }.merge(account: account)) }
        let!(:session) { create(:contact_inbox, contact: owner, inbox: inbox) }

        it 'keeps both contacts when another session is verified' do
          create(:contact_inbox, contact: owner, inbox: inbox, hmac_verified: true)
          rows_before = [owner.reload.attributes, other.reload.attributes]

          identify(owner, session, { route => value })

          expect([owner.reload.attributes, other.reload.attributes]).to eq rows_before
          expect(session.reload.contact_id).to eq owner.id
        end

        it 'still stores the name when another session is verified' do
          create(:contact_inbox, contact: owner, inbox: inbox, hmac_verified: true)

          identify(owner, session, { route => value }.merge(name: 'Typed name'))

          expect(owner.reload.name).to eq 'Typed name'
        end

        it 'merges the contacts when no session is verified' do
          expect(identify(owner, session, { route => value }).id).to eq other.id
          expect(Contact.exists?(owner.id)).to be(false)
        end
      end
    end

    it 'merges the contacts when the session is verified' do
      other = create(:contact, account: account, email: 'other@test.com')
      session = create(:contact_inbox, contact: owner, inbox: inbox, hmac_verified: true)

      expect(identify(owner, session, { email: 'other@test.com' }).id).to eq other.id
    end
  end

  it 'keeps the name when a session sends the email of its own contact and the caller retains names' do
    owner.update!(identifier: nil)
    create(:contact_inbox, contact: owner, inbox: inbox, hmac_verified: true)
    session = create(:contact_inbox, contact: owner, inbox: inbox)

    described_class.new(contact: owner, contact_inbox: session, params: { email: 'customer@test.com', name: 'Typed name' },
                        retain_original_contact_name: true).perform

    expect(owner.reload.name).to eq 'Customer'
  end
end
