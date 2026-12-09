require 'rails_helper'

describe ContactIdentifyAction do
  subject(:contact_identify) { described_class.new(contact: contact, contact_inbox: contact_inbox, params: params).perform }

  let!(:account) { create(:account) }
  let(:custom_attributes) { { test: 'test', test1: 'test1' } }
  let!(:contact) { create(:contact, account: account, custom_attributes: custom_attributes) }
  let!(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: create(:inbox, account: account)) }
  let(:params) do
    { name: 'test', identifier: 'test_id', additional_attributes: { location: 'Bengaulru', company_name: 'Meta' },
      custom_attributes: { test: 'new test', test2: 'test2' } }
  end

  describe '#perform' do
    it 'updates the contact' do
      expect(Avatar::AvatarFromUrlJob).not_to receive(:perform_later).with(contact, params[:avatar_url])
      contact_identify
      expect(contact.reload.name).to eq 'test'
      # custom attributes are merged properly without overwriting existing ones
      expect(contact.custom_attributes).to eq({ 'test' => 'new test', 'test1' => 'test1', 'test2' => 'test2' })
      expect(contact.additional_attributes).to eq({ 'company_name' => 'Meta', 'location' => 'Bengaulru' })
      expect(contact.reload.identifier).to eq 'test_id'
    end

    it 'will not call avatar job if avatar is already attached' do
      contact.avatar.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
      expect(Avatar::AvatarFromUrlJob).not_to receive(:perform_later).with(contact, params[:avatar_url])
      contact_identify
    end

    it 'merge deeply nested additional attributes' do
      create(:contact, account: account, identifier: '', email: 'test@test.com',
                       additional_attributes: { location: 'Bengaulru', company_name: 'Meta', social_profiles: { linkedin: 'saras' } })
      params = { email: 'test@test.com', additional_attributes: { social_profiles: { twitter: 'saras' } } }
      result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: params).perform
      expect(result.additional_attributes['social_profiles']).to eq({ 'linkedin' => 'saras', 'twitter' => 'saras' })
    end

    it 'enqueues avatar job when valid avatar url parameter is passed' do
      params = { name: 'test', avatar_url: 'https://chatwoot-assets.local/sample.png' }
      expect(Avatar::AvatarFromUrlJob).to receive(:perform_later).with(contact, params[:avatar_url]).once
      described_class.new(contact: contact, contact_inbox: contact_inbox, params: params).perform
    end

    it 'does not enqueue avatar job when invalid avatar url parameter is passed' do
      params = { name: 'test', avatar_url: 'invalid-url' }
      expect(Avatar::AvatarFromUrlJob).not_to receive(:perform_later)
      described_class.new(contact: contact, contact_inbox: contact_inbox, params: params).perform
    end

    context 'when contact with same identifier exists' do
      it 'merges the current contact to identified contact' do
        existing_identified_contact = create(:contact, account: account, identifier: 'test_id')
        result = contact_identify
        expect(result.id).to eq existing_identified_contact.id
        expect(result.name).to eq params[:name]
        expect { contact.reload }.to raise_error(ActiveRecord::RecordNotFound)
      end
    end

    context 'when contact with same email exists' do
      it 'merges the current contact to email contact' do
        existing_email_contact = create(:contact, account: account, email: 'test@test.com', name: 'old name')
        params = { name: 'new name', email: 'test@test.com' }
        result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: params).perform
        expect(result.id).to eq existing_email_contact.id
        expect(result.name).to eq 'new name'
        expect { contact.reload }.to raise_error(ActiveRecord::RecordNotFound)
      end

      it 'will not merge the current contact to email contact if identifier of email contact is different' do
        existing_email_contact = create(:contact, account: account, identifier: '1', email: 'test@test.com')
        params = { identifier: '2', email: 'test@test.com' }
        result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: params).perform
        expect(result.id).not_to eq existing_email_contact.id
        expect(result.identifier).to eq params[:identifier]
        expect(result.email).to be_nil
      end
    end

    context 'when contact with same phone_number exists' do
      it 'merges the current contact to phone_number contact' do
        existing_phone_number_contact = create(:contact, account: account, phone_number: '+919999888877')
        params = { phone_number: '+919999888877' }
        result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: params).perform
        expect(result.id).to eq existing_phone_number_contact.id
        expect(result.name).to eq existing_phone_number_contact.name
        expect { contact.reload }.to raise_error(ActiveRecord::RecordNotFound)
      end

      it 'will not merge the current contact to phone contact if identifier of phone contact is different' do
        existing_phone_number_contact = create(:contact, account: account, identifier: '1', phone_number: '+919999888877')
        params = { identifier: '2', phone_number: '+919999888877' }
        result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: params).perform
        expect(result.id).not_to eq existing_phone_number_contact.id
        expect(result.identifier).to eq params[:identifier]
        expect(result.email).to be_nil
      end

      it 'will not overide the phone contacts email when params contains different email' do
        existing_phone_number_contact = create(:contact, account: account, email: '1@test.com', phone_number: '+919999888877')
        params = { email: '2@test.com', phone_number: '+919999888877' }
        result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: params).perform
        expect(result.id).not_to eq existing_phone_number_contact.id
        expect(result.email).to eq params[:email]
        expect(result.phone_number).to be_nil
      end
    end

    context 'when a request without an identifier matches an identified contact' do
      it 'merges into the identified contact via a matching email' do
        identified_contact = create(:contact, account: account, identifier: 'customer-1', email: 'customer@test.com', name: 'Customer')
        params = { email: 'customer@test.com', name: 'New name' }
        result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: params).perform
        expect(result.id).to eq identified_contact.id
        expect(identified_contact.reload.name).to eq 'New name'
      end

      it 'merges into the identified contact via a matching phone_number' do
        identified_contact = create(:contact, account: account, identifier: 'customer-1', phone_number: '+919999888877')
        params = { phone_number: '+919999888877' }
        result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: params).perform
        expect(result.id).to eq identified_contact.id
        expect { contact.reload }.to raise_error(ActiveRecord::RecordNotFound)
      end

      it 'does not merge into the identified contact on an inbox that requires identity validation' do
        contact_inbox.inbox.channel.update!(hmac_mandatory: true)
        identified_contact = create(:contact, account: account, identifier: 'customer-1', email: 'customer@test.com', name: 'Customer')

        result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: { email: 'customer@test.com', name: 'Visitor' }).perform

        expect(result.id).to eq contact.id
        expect(result.email).to be_nil
        expect(identified_contact.reload.name).to eq 'Customer'
      end

      it 'does not merge a contact that has its own identifier into another identified contact' do
        contact.update!(identifier: 'visitor-1')
        contact_inbox.update!(hmac_verified: true)
        identified_contact = create(:contact, account: account, identifier: 'customer-1', email: 'customer@test.com')

        result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: { email: 'customer@test.com' }).perform

        expect(result.id).to eq contact.id
        expect(contact_inbox.reload.contact_id).to eq contact.id
        expect(identified_contact.reload).to be_present
      end

      it 'does not merge a verified session whose contact has no identifier' do
        contact_inbox.update!(hmac_verified: true)
        identified_contact = create(:contact, account: account, identifier: 'customer-1', email: 'customer@test.com')

        result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: { email: 'customer@test.com' }).perform

        expect(result.id).to eq contact.id
        expect(contact_inbox.reload.contact_id).to eq contact.id
        expect(identified_contact.reload).to be_present
      end
    end

    context 'when a trusted source has verified values of the contact' do
      def verified_contact(attributes)
        customer = create(:contact, { account: account, identifier: 'customer-1' }.merge(attributes))
        customer.assign_verified_attributes(attributes, source: 'jwt')
        customer.save!
        customer
      end

      it 'does not let a visitor who merges into the contact change its verified values' do
        customer = verified_contact(name: 'Customer', email: 'customer@test.com', phone_number: '+919999888877')
        params = { email: 'customer@test.com', name: 'Visitor', phone_number: '+911111111111' }

        result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: params).perform

        expect(result.id).to eq customer.id
        expect(customer.reload).to have_attributes(name: 'Customer', email: 'customer@test.com', phone_number: '+919999888877')
        expect(%w[name email phone_number].map { |attribute| customer.attribute_verified?(attribute) }).to all(be(true))
      end

      it 'lets the visitor change a value that is not verified' do
        customer = verified_contact(email: 'customer@test.com')
        customer.update!(name: 'Customer')

        described_class.new(contact: contact, contact_inbox: contact_inbox, params: { email: 'customer@test.com', name: 'Visitor' }).perform

        expect(customer.reload.name).to eq 'Visitor'
        expect(customer.attribute_verified?(:name)).to be(false)
        expect(customer.attribute_verified?(:email)).to be(true)
      end

      it 'does not merge into the contact of a phone number when that contact has another email' do
        contact.update!(identifier: 'visitor-1')
        contact.assign_verified_attributes({ email: 'visitor@test.com' }, source: 'jwt')
        contact.save!
        phone_contact = create(:contact, account: account, phone_number: '+919999888877', email: 'other@test.com')
        params = { identifier: 'visitor-1', email: 'visitor@test.com', phone_number: '+919999888877' }

        result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: params).perform

        expect(result.id).to eq contact.id
        expect(contact.reload.phone_number).to be_nil
        expect(phone_contact.reload.email).to eq 'other@test.com'
      end

      it 'does not match another contact after it merged into a contact with a verified value' do
        customer = verified_contact(email: 'customer@test.com')
        other_contact = create(:contact, account: account, phone_number: '+911111111111')
        params = { email: 'customer@test.com', phone_number: '+911111111111' }

        result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: params).perform

        expect(result.id).to eq customer.id
        expect(customer.reload).to have_attributes(email: 'customer@test.com', phone_number: nil)
        expect(other_contact.reload.phone_number).to eq '+911111111111'
      end

      it 'does not match another contact through a value the visitor cannot change' do
        contact.update!(identifier: 'visitor-1')
        contact.assign_verified_attributes({ email: 'visitor@test.com' }, source: 'jwt')
        contact.save!
        other_contact = create(:contact, account: account, email: 'other@test.com')

        result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: { email: 'other@test.com' }).perform

        expect(result.id).to eq contact.id
        expect(contact.reload.email).to eq 'visitor@test.com'
        expect(other_contact.reload).to be_present
      end

      it 'does not let a visitor move a contact with a verified identifier to another identifier' do
        contact.assign_verified_attributes({ identifier: 'visitor-1' }, source: 'jwt')
        contact.save!
        other_contact = create(:contact, account: account, identifier: 'customer-9')

        result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: { identifier: 'customer-9' }).perform

        expect(result.id).to eq contact.id
        expect(contact.reload.identifier).to eq 'visitor-1'
        expect(other_contact.reload).to be_present
      end

      it 'does not merge a request that names the identifier of a token identified contact into it' do
        customer = verified_contact(identifier: 'customer-1')
        customer.update!(name: 'Customer')

        result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: { identifier: 'customer-1', name: 'Visitor' }).perform

        expect(result.id).to eq contact.id
        expect(contact.reload).to have_attributes(identifier: nil, name: 'Visitor')
        expect(customer.reload).to have_attributes(identifier: 'customer-1', name: 'Customer')
        expect(customer.identity_verified?).to be(true)
      end

      [
        { name: 'email', params: { identifier: 'customer-1', email: 'customer@test.com' } },
        { name: 'phone number', params: { identifier: 'customer-1', phone_number: '+919999888877' } }
      ].each do |match|
        it "does not merge a request that names the identifier of a token identified contact found through its #{match[:name]}" do
          customer = verified_contact(identifier: 'customer-1')
          customer.update!(email: 'customer@test.com', phone_number: '+919999888877')

          result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: match[:params]).perform

          expect(result.id).to eq contact.id
          expect(contact.reload).to have_attributes(identifier: nil, email: nil, phone_number: nil)
          expect(customer.reload).to have_attributes(identifier: 'customer-1', email: 'customer@test.com', phone_number: '+919999888877')
        end
      end

      it 'does not merge a request that names the identifier of a contact whose identifier is not verified but whose email is' do
        customer = verified_contact(email: 'customer@test.com')
        customer.update!(name: 'Customer')

        result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: { identifier: 'customer-1', name: 'Visitor' }).perform

        expect(result.id).to eq contact.id
        expect(contact.reload).to have_attributes(identifier: nil, name: 'Visitor')
        expect(customer.reload).to have_attributes(identifier: 'customer-1', name: 'Customer')
      end

      # An agent or an integration changed the identifier after a token verified it. The email and phone marks still count.
      requests_with_old_identifier = [
        { name: 'email', params: { identifier: 'customer-1', email: 'customer@test.com' } },
        { name: 'phone number', params: { identifier: 'customer-1', phone_number: '+919999888877' } }
      ]
      [nil, 'crm-9981'].each do |current_identifier|
        context "when the identifier of the contact changed to #{current_identifier.inspect}" do
          let!(:customer) do
            verified_contact(identifier: 'customer-1', email: 'customer@test.com', phone_number: '+919999888877').tap do |verified|
              verified.update!(identifier: current_identifier)
            end
          end

          requests_with_old_identifier.each do |match|
            it "does not merge a request that names the old identifier and the #{match[:name]} of the contact" do
              result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: match[:params]).perform

              expect(result.id).to eq contact.id
              expect(contact.reload).to have_attributes(identifier: 'customer-1', email: nil, phone_number: nil)
              expect(customer.reload).to have_attributes(identifier: current_identifier, email: 'customer@test.com', phone_number: '+919999888877')
              expect(customer.identity_verified?).to be(false)
            end
          end

          it 'does not merge a verified session that sends only the email of the contact' do
            contact_inbox.update!(hmac_verified: true)

            result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: { email: 'customer@test.com' }).perform

            expect(result.id).to eq contact.id
            expect(contact.reload.email).to be_nil
            expect(customer.reload.contact_inboxes).to be_empty
          end

          it 'does not merge a client API session that sends only the email of the contact' do
            api_inbox = create(:inbox, account: account, channel: create(:channel_api, account: account))
            api_session = create(:contact_inbox, contact: contact, inbox: api_inbox)

            result = described_class.new(contact: contact, contact_inbox: api_session, params: { email: 'customer@test.com' }).perform

            expect(result.id).to eq contact.id
            expect(contact.reload.email).to be_nil
            expect(customer.reload.contact_inboxes).to be_empty
          end

          it 'merges an anonymous visitor through a typed email and keeps the verified values' do
            params = { email: 'customer@test.com', name: 'Visitor', phone_number: '+911111111111' }

            result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: params).perform

            expect(result.id).to eq customer.id
            expect(customer.reload).to have_attributes(identifier: current_identifier, name: 'Visitor', email: 'customer@test.com',
                                                       phone_number: '+919999888877')
            expect(customer.attribute_verified?(:email)).to be(true)
            expect(customer.attribute_verified?(:phone_number)).to be(true)
          end
        end
      end

      [
        { name: 'phone number', holder: { phone_number: '+919999888877' } },
        { name: 'email', holder: { email: 'other@test.com' } }
      ].each do |match|
        it "does not merge a contact with a verified value into an unidentified contact that holds the requested #{match[:name]}" do
          contact.assign_verified_attributes({ identifier: 'visitor-1' }, source: 'jwt')
          contact.save!
          holder = create(:contact, account: account, **match[:holder])

          result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: match[:holder].merge(name: 'Visitor'),
                                       retain_original_contact_name: true).perform

          expect(result.id).to eq contact.id
          expect(contact.reload).to have_attributes(identifier: 'visitor-1', name: 'Visitor', email: nil, phone_number: nil)
          expect(holder.reload).to have_attributes(match[:holder])
        end
      end

      it 'merges an anonymous visitor into a token identified contact through a typed email' do
        customer = verified_contact(identifier: 'customer-1', name: 'Customer', email: 'customer@test.com')
        params = { email: 'customer@test.com', name: 'Visitor', phone_number: '+919999888877', custom_attributes: { plan: 'pro' } }

        result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: params).perform

        expect(result.id).to eq customer.id
        expect(contact_inbox.reload).to have_attributes(contact_id: customer.id, hmac_verified: false)
        expect(customer.reload).to have_attributes(identifier: 'customer-1', name: 'Customer', email: 'customer@test.com',
                                                   phone_number: '+919999888877')
        expect(customer.custom_attributes).to include('plan' => 'pro')
        expect(%w[identifier name email].map { |attribute| customer.attribute_verified?(attribute) }).to all(be(true))
      end
    end

    context 'when contacts with blank identifiers exist and identify action is called with blank identifier' do
      it 'updates the attributes of contact passed in to identify action' do
        create(:contact, account: account, identifier: '')
        params = { identifier: '', name: 'new name' }
        result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: params).perform
        expect(result.id).to eq contact.id
        expect(result.name).to eq 'new name'
      end
    end

    context 'when retain_original_contact_name is set to true' do
      it 'will not update the name of the existing contact' do
        existing_email_contact = create(:contact, account: account, name: 'old name', email: 'test@test.com')
        params = { email: 'test@test.com', name: 'new name' }
        result = described_class.new(contact: contact, contact_inbox: contact_inbox, params: params, retain_original_contact_name: true).perform
        expect(result.id).to eq existing_email_contact.id
        expect(result.name).to eq 'old name'
        expect { contact.reload }.to raise_error(ActiveRecord::RecordNotFound)
      end
    end

    context 'when discard_invalid_attrs is set to false' do
      it 'will not update the name of the existing contact' do
        params = { email: 'blah blah blah', name: 'new name' }
        expect do
          described_class.new(contact: contact, contact_inbox: contact_inbox, params: params, retain_original_contact_name: true).perform
        end.to raise_error(ActiveRecord::RecordInvalid)
      end
    end

    context 'when discard_invalid_attrs is set to true' do
      it 'will not update the name of the existing contact' do
        params = { phone_number: 'blahblah blah', name: 'new name' }
        described_class.new(contact: contact, contact_inbox: contact_inbox, params: params, discard_invalid_attrs: true).perform
        expect(contact.reload.name).to eq 'new name'
        expect(contact.phone_number).to be_nil
      end

      it 'discards a phone number that has text prefixed to a valid number' do
        params = { phone_number: 'abc+12312312321', name: 'new name' }
        described_class.new(contact: contact, contact_inbox: contact_inbox, params: params, discard_invalid_attrs: true).perform
        expect(contact.reload.name).to eq 'new name'
        expect(contact.phone_number).to be_nil
      end
    end

    context 'when params have not changed' do
      it 'skips save and does not issue an UPDATE query' do
        contact.update!(name: 'test', identifier: 'test_id', custom_attributes: { test: 'test', test1: 'test1' })
        params = { name: 'test', identifier: 'test_id', custom_attributes: { test: 'test', test1: 'test1' } }

        # any_instance is needed because merge lookup can reassign @contact to a different Ruby object
        expect_any_instance_of(Contact).not_to receive(:save!) # rubocop:disable RSpec/AnyInstance
        described_class.new(contact: contact, contact_inbox: contact_inbox, params: params).perform
      end

      it 'still enqueues avatar job even when attributes have not changed' do
        contact.update!(name: 'test')
        params = { name: 'test', avatar_url: 'https://chatwoot-assets.local/sample.png' }

        expect(Avatar::AvatarFromUrlJob).to receive(:perform_later).with(contact, params[:avatar_url]).once
        described_class.new(contact: contact, contact_inbox: contact_inbox, params: params).perform
      end
    end
  end
end
