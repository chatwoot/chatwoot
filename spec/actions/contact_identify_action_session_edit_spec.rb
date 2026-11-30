require 'rails_helper'

# Checks one rule:
#
#   A session that did not pass identity validation never changes a contact that another session verified.
#
# The rule has three parts. Such a session cannot write the contact's details, cannot add its own details
# when it joins the contact, and cannot merge the contact into another one.
#
# The examples cover these dimensions:
#   - whether the session is verified, and whether another session of the contact is verified
#   - each detail a session can send
#   - each detail that can match a visitor to the contact, or the contact to another one
# A combination the rule allows keeps the behaviour it had before the rule.
describe ContactIdentifyAction do
  let(:account) { create(:account) }
  # A web widget inbox that does not require identity validation
  let(:inbox) { create(:inbox, account: account) }
  let(:owner_details) do
    { identifier: 'customer-1', name: 'Customer', email: 'customer@test.com', phone_number: '+14155550100',
      custom_attributes: { 'plan' => 'pro' }, additional_attributes: { 'city' => 'Kochi' } }
  end
  let!(:owner) { create(:contact, account: account, **owner_details) }

  def identify(contact, session, params)
    described_class.new(contact: contact, contact_inbox: session, params: params).perform
  end

  def details_of(contact)
    contact.reload.attributes.slice('identifier', 'name', 'email', 'phone_number', 'custom_attributes', 'additional_attributes').symbolize_keys
  end

  # Each detail a session can send, with the value the contact holds after an allowed write
  writes = {
    name: [{ name: 'Visitor' }, 'Visitor'],
    email: [{ email: 'visitor@test.com' }, 'visitor@test.com'],
    phone_number: [{ phone_number: '+14155550101' }, '+14155550101'],
    identifier: [{ identifier: 'visitor-1' }, 'visitor-1'],
    custom_attributes: [{ custom_attributes: { plan: 'free' } }, { 'plan' => 'free' }],
    additional_attributes: [{ additional_attributes: { city: 'Pune' } }, { 'city' => 'Pune' }]
  }

  describe 'a write from a session that belongs to the contact' do
    [true, false].each do |session_verified|
      [true, false].each do |another_session_verified|
        may_write = session_verified || !another_session_verified

        context "when the session is #{session_verified ? 'verified' : 'not verified'} " \
                "and #{another_session_verified ? 'another session is verified' : 'no other session is verified'}" do
          let!(:session) { create(:contact_inbox, contact: owner, inbox: inbox, hmac_verified: session_verified) }

          before { create(:contact_inbox, contact: owner, inbox: inbox, hmac_verified: another_session_verified) }

          writes.each do |attribute, (params, stored_value)|
            if may_write
              it "changes #{attribute}" do
                identify(owner, session, params)

                expect(owner.reload.public_send(attribute)).to eq stored_value
              end
            else
              it "leaves the contact as it is when the request sends #{attribute}" do
                expect { identify(owner, session, params) }.not_to(change { owner.reload.attributes })
              end
            end
          end

          it "#{may_write ? 'fetches' : 'does not fetch'} an avatar" do
            expectation = may_write ? :to : :not_to
            expect(Avatar::AvatarFromUrlJob).public_send(expectation, receive(:perform_later))

            identify(owner, session, { avatar_url: 'https://chatwoot-assets.local/sample.png' })
          end
        end
      end
    end
  end

  describe 'a write when the verified session is on another inbox' do
    let!(:session) { create(:contact_inbox, contact: owner, inbox: inbox) }

    before { create(:contact_inbox, contact: owner, inbox: create(:channel_api, account: account).inbox, hmac_verified: true) }

    it 'leaves the contact as it is' do
      expect { identify(owner, session, { name: 'Visitor', email: 'visitor@test.com' }) }.not_to(change { owner.reload.attributes })
    end
  end

  describe 'a visitor who joins the contact' do
    let!(:visitor) do
      create(:contact, account: account, name: 'Visitor', custom_attributes: { 'seat' => '12A' }, additional_attributes: { 'browser' => 'Firefox' })
    end
    let!(:session) { create(:contact_inbox, contact: visitor, inbox: inbox) }
    let(:typed_details) { { name: 'Typed name', custom_attributes: { plan: 'free' } } }

    # Each detail that can match the visitor to the contact
    match_routes = {
      email: { email: 'customer@test.com' },
      phone_number: { phone_number: '+14155550100' },
      identifier: { identifier: 'customer-1' }
    }

    match_routes.each do |route, matching_detail|
      context "when the visitor matches a contact with a verified session by #{route}" do
        before { create(:contact_inbox, contact: owner, inbox: inbox, hmac_verified: true) }

        it 'joins the contact and adds none of its details' do
          result = identify(visitor, session, matching_detail.merge(typed_details))

          expect(result.id).to eq owner.id
          expect(session.reload.contact_id).to eq owner.id
          expect(Contact.exists?(visitor.id)).to be(false)
          expect(details_of(owner)).to eq owner_details
        end
      end

      context "when the visitor matches a contact with no verified session by #{route}" do
        it 'joins the contact and adds its details' do
          result = identify(visitor, session, matching_detail.merge(typed_details))

          expect(result.id).to eq owner.id
          expect(Contact.exists?(visitor.id)).to be(false)
          expect(details_of(owner)).to eq owner_details.merge(
            name: 'Typed name', custom_attributes: { 'plan' => 'free', 'seat' => '12A' },
            additional_attributes: { 'city' => 'Kochi', 'browser' => 'Firefox' }
          )
        end
      end
    end

    context 'when the session is verified and matches a contact with a verified session by identifier' do
      before do
        session.update!(hmac_verified: true)
        create(:contact_inbox, contact: owner, inbox: inbox, hmac_verified: true)
      end

      it 'joins the contact and adds its details' do
        identify(visitor, session, { identifier: 'customer-1' }.merge(typed_details))

        expect(details_of(owner)).to include(name: 'Typed name', custom_attributes: { 'plan' => 'free', 'seat' => '12A' })
      end
    end
  end

  describe 'a session that belongs to the contact and matches another contact' do
    # Each detail that can match the session's contact to another contact
    merge_routes = {
      email: { email: 'other@test.com' },
      phone_number: { phone_number: '+14155550103' },
      identifier: { identifier: 'customer-2' }
    }

    merge_routes.each do |route, params|
      context "when the request matches another contact by #{route}" do
        let!(:other) { create(:contact, account: account, name: 'Other', **params) }

        it 'keeps both contacts as they are when the session is not verified and another session is verified' do
          session = create(:contact_inbox, contact: owner, inbox: inbox)
          create(:contact_inbox, contact: owner, inbox: inbox, hmac_verified: true)

          rows_before = [owner.reload.attributes, other.reload.attributes]

          identify(owner, session, params)

          expect([owner.reload.attributes, other.reload.attributes]).to eq rows_before
          expect(session.reload.contact_id).to eq owner.id
        end

        it 'merges the contact into the other one when the session is verified' do
          session = create(:contact_inbox, contact: owner, inbox: inbox, hmac_verified: true)

          result = identify(owner, session, params)

          expect(result.id).to eq other.id
          expect(Contact.exists?(owner.id)).to be(false)
        end

        it 'merges the contact into the other one when no session is verified' do
          session = create(:contact_inbox, contact: owner, inbox: inbox)

          result = identify(owner, session, params)

          expect(result.id).to eq other.id
          expect(Contact.exists?(owner.id)).to be(false)
        end
      end
    end
  end

  describe 'a visitor who joins, then writes, then matches another contact' do
    let!(:visitor) { create(:contact, account: account, name: 'Visitor') }
    let!(:session) { create(:contact_inbox, contact: visitor, inbox: inbox) }
    let!(:other) { create(:contact, account: account, name: 'Other', phone_number: '+14155550103') }

    before { create(:contact_inbox, contact: owner, inbox: inbox, hmac_verified: true) }

    it 'leaves the contact with a verified session as it was after every step' do
      joined = identify(visitor, session, { email: 'customer@test.com', name: 'Typed name' })
      expect(joined.id).to eq owner.id
      expect(details_of(owner)).to eq owner_details

      identify(joined, session.reload, { email: 'visitor@test.com', name: 'Typed name', custom_attributes: { plan: 'free' } })
      expect(details_of(owner)).to eq owner_details

      result = identify(owner.reload, session.reload, { phone_number: '+14155550103' })
      expect(result.id).to eq owner.id
      expect(details_of(owner)).to eq owner_details
      expect(other.reload).to have_attributes(name: 'Other', phone_number: '+14155550103', identifier: nil)
    end
  end
end
