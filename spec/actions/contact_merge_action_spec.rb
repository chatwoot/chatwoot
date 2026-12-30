require 'rails_helper'

describe ContactMergeAction do
  subject(:contact_merge) { described_class.new(account: account, base_contact: base_contact, mergee_contact: mergee_contact).perform }

  let!(:account) { create(:account) }
  let!(:base_contact) do
    create(:contact, identifier: 'base_contact', email: 'old@old.com', phone_number: '', custom_attributes: { val_test: 'old', val_empty_old: '' },
                     account: account)
  end
  let!(:mergee_contact) do
    create(:contact, identifier: '', email: 'new@new.com', phone_number: '+12212345',
                     custom_attributes: { val_test: 'new', val_new: 'new', val_empty_new: '' }, account: account)
  end

  before do
    2.times.each do
      create(:conversation, contact: base_contact)
      create(:conversation, contact: mergee_contact)
      create(:message, sender: mergee_contact)
      create(:note, contact: mergee_contact, account: mergee_contact.account)
    end
  end

  describe '#perform' do
    it 'deletes mergee_contact' do
      contact_merge
      expect { mergee_contact.reload }.to raise_error(ActiveRecord::RecordNotFound)
    end

    it 'copies information from mergee contact to base contact' do
      contact_merge
      base_contact.reload
      expect(base_contact.identifier).to eq('base_contact')
      expect(base_contact.email).to eq('old@old.com')
      expect(base_contact.phone_number).to eq('+12212345')
      expect(base_contact.custom_attributes['val_test']).to eq('old')
      expect(base_contact.custom_attributes['val_new']).to eq('new')
      expect(base_contact.custom_attributes['val_empty_old']).to eq('')
      expect(base_contact.custom_attributes['val_empty_new']).to eq('')
    end

    context 'when base contact and merge contact are same' do
      it 'does not delete contact' do
        mergee_contact = base_contact
        contact_merge
        expect(mergee_contact.reload).not_to be_nil
      end
    end

    context 'when mergee contact has conversations' do
      it 'moves the conversations to base contact' do
        contact_merge
        expect(base_contact.conversations.count).to be 4
      end
    end

    context 'when mergee contact has contact inboxes' do
      it 'moves the contact inboxes to base contact' do
        contact_merge
        expect(base_contact.contact_inboxes.count).to be 4
      end
    end

    context 'when mergee contact has messages' do
      it 'moves the messages to base contact' do
        contact_merge
        expect(base_contact.messages.count).to be 2
      end
    end

    context 'when mergee contact has notes' do
      it 'moves the notes to base contact' do
        expect(base_contact.notes.count).to be 0
        expect(mergee_contact.notes.count).to be 2

        contact_merge

        expect(base_contact.reload.notes.count).to be 2
      end
    end

    context 'when mergee contact has labels' do
      it 'adds the labels to base contact' do
        base_contact.update!(label_list: %w[vip])
        mergee_contact.update!(label_list: %w[vip churn-risk])

        contact_merge

        expect(base_contact.reload.label_list).to match_array(%w[vip churn-risk])
      end
    end

    context 'when mergee contact has a higher contact type' do
      let(:mergee_contact) { create(:contact, account: account, email: 'new@new.com', contact_type: :customer) }

      it 'keeps the higher contact type on base contact' do
        contact_merge
        expect(base_contact.reload).to be_customer
      end
    end

    context 'when a trusted source has verified values of the contacts' do
      def verify(contact, attributes)
        contact.assign_verified_attributes(attributes, source: 'jwt')
        contact.save!
      end

      it 'takes a verified value of the mergee contact over an unverified value of the base contact' do
        verify(mergee_contact, email: 'new@new.com')

        contact_merge

        expect(base_contact.reload.email).to eq('new@new.com')
        expect(base_contact.attribute_verified?(:email)).to be(true)
      end

      it 'keeps a verified value of the base contact over an unverified value of the mergee contact' do
        verify(base_contact, email: 'old@old.com')

        contact_merge

        expect(base_contact.reload.email).to eq('old@old.com')
        expect(base_contact.attribute_verified?(:email)).to be(true)
      end

      it 'keeps the value of the base contact when both values are verified' do
        verify(base_contact, email: 'old@old.com')
        verify(mergee_contact, email: 'new@new.com')

        contact_merge

        expect(base_contact.reload.email).to eq('old@old.com')
        expect(base_contact.attribute_verified?(:email)).to be(true)
      end

      it 'keeps the value of the base contact when neither value is verified' do
        contact_merge

        expect(base_contact.reload.email).to eq('old@old.com')
        expect(base_contact.attribute_verified?(:email)).to be(false)
      end

      it 'does not mark a value that the base contact takes from an unverified mergee contact' do
        contact_merge

        expect(base_contact.reload.phone_number).to eq('+12212345')
        expect(base_contact.attribute_verified?(:phone_number)).to be(false)
      end

      context 'when the contacts have verified sessions' do
        let(:inbox) { create(:inbox, account: account) }
        let!(:base_session) { create(:contact_inbox, contact: base_contact, inbox: inbox, hmac_verified: true) }
        let!(:mergee_session) { create(:contact_inbox, contact: mergee_contact, inbox: inbox, hmac_verified: true) }

        it 'clears the HMAC flag of every session when the base contact is token identified' do
          verify(base_contact, identifier: 'base_contact')

          contact_merge

          expect(mergee_session.reload).to have_attributes(contact_id: base_contact.id, hmac_verified: false)
          expect(base_session.reload.hmac_verified).to be(false)
        end

        it 'clears the HMAC flag of every session when the base contact takes the verified identifier of the mergee contact' do
          verify(mergee_contact, identifier: 'mergee_contact')

          contact_merge

          expect(base_contact.reload.identifier).to eq('mergee_contact')
          expect(base_contact.identity_verified?).to be(true)
          expect(base_session.reload.hmac_verified).to be(false)
          expect(mergee_session.reload).to have_attributes(contact_id: base_contact.id, hmac_verified: false)
        end

        it 'clears the HMAC flag of every session when both contacts are token identified with different identifiers' do
          verify(base_contact, identifier: 'base_contact')
          verify(mergee_contact, identifier: 'mergee_contact')

          contact_merge

          expect(base_contact.reload.identifier).to eq('base_contact')
          expect(mergee_session.reload.hmac_verified).to be(false)
          expect(base_session.reload.hmac_verified).to be(false)
        end

        it 'does not bring back a mark whose identifier was removed' do
          verify(base_contact, identifier: 'customer-1')
          base_contact.update!(identifier: nil)
          mergee_contact.update!(identifier: 'customer-1')

          contact_merge

          expect(base_contact.reload.identifier).to eq('customer-1')
          expect(base_contact.identity_verified?).to be(false)
        end

        it 'reads a mark that a token wrote after the contacts were loaded' do
          base_contact
          verify(Contact.find(mergee_contact.id), identifier: 'mergee_contact')

          contact_merge

          expect(base_contact.reload.identifier).to eq('mergee_contact')
          expect(base_contact.identity_verified?).to be(true)
          expect(base_session.reload.hmac_verified).to be(false)
        end

        it 'keeps every session verified when neither contact is token identified' do
          contact_merge

          expect(mergee_session.reload).to have_attributes(contact_id: base_contact.id, hmac_verified: true)
          expect(base_session.reload.hmac_verified).to be(true)
        end
      end
    end

    context 'when a contact has a token session' do
      let(:inbox) { create(:inbox, account: account) }
      let!(:token_contact) { create(:contact, account: account) }
      let!(:token_session) { create(:contact_inbox, contact: token_contact, inbox: inbox) }
      let!(:other_contact) { create(:contact, account: account) }
      let!(:other_session) { create(:contact_inbox, contact: other_contact, inbox: inbox) }

      def identify(session, identifier)
        ContactIdentity::VerifiedIdentifyAction.new(contact_inbox: session, source: 'jwt', identifier: identifier).perform
      end

      def merge_action(base, mergee)
        described_class.new(account: account, base_contact: base.reload, mergee_contact: mergee.reload)
      end

      it 'counts the session only on a contact with the identifier it proved' do
        identify(token_session, 'user-1')
        identify(other_session, 'user-9')

        merge_action(other_contact, token_contact).perform

        expect(token_session.reload.contact_id).to eq(other_contact.id)
        expect(token_session).not_to be_verified
        expect(other_session.reload).to be_verified
      end

      it 'keeps the session when the other contact takes its identifier' do
        identify(token_session, 'user-1')

        merge_action(other_contact, token_contact).perform

        expect(token_session.reload.contact.identifier).to eq('user-1')
        expect(token_session).to be_verified
        expect(other_session.reload).not_to be_verified
      end

      context 'when a token arrives while the merge moves the records' do
        def merge_with_token_during(base, mergee, **claims)
          action = merge_action(base, mergee)
          allow(action).to receive(:merge_contact_inboxes).and_wrap_original do |merge_contact_inboxes|
            ContactIdentity::VerifiedIdentifyAction.new(contact_inbox: token_session, source: 'jwt', identifier: 'user-1', **claims).perform
            merge_contact_inboxes.call
          end
          action.perform
        end

        it 'keeps the identity of the base contact when both contacts are token identified' do
          identify(other_session, 'user-9')

          merge_with_token_during(token_contact, other_contact)

          expect(token_contact.reload.identifier).to eq('user-1')
          expect(token_session.reload).to be_verified
          expect(other_session.reload).not_to be_verified
        end

        it 'does not count the session when the base contact has another verified identifier' do
          identify(other_session, 'user-9')

          merge_with_token_during(other_contact, token_contact)

          expect(other_contact.reload.identifier).to eq('user-9')
          expect(token_session.reload).not_to be_verified
          expect(other_session.reload).to be_verified
        end

        %w[base mergee].each do |role|
          it "keeps the signed values and clears the HMAC flags when the token is for the #{role} contact" do
            # A blank name would take the name of the other contact if the merge used the copy it loaded first.
            token_contact.update!(identifier: 'user-1', name: '')
            other_session.update!(hmac_verified: true)
            contacts = role == 'base' ? [token_contact, other_contact] : [other_contact, token_contact]

            merge_with_token_during(*contacts, name: 'Priya Signed')

            survivor = token_session.reload.contact
            expect(survivor).to eq(contacts.first)
            expect(survivor).to have_attributes(identifier: 'user-1', name: 'Priya Signed')
            expect(survivor.attribute_verified?(:identifier)).to be(true)
            expect(survivor.attribute_verified?(:name)).to be(true)
            expect(token_session).to be_verified
            expect(other_session.reload.hmac_verified).to be(false)
          end
        end
      end
    end

    context 'when contacts belong to a different account' do
      it 'throws an exception' do
        new_account = create(:account)
        expect do
          described_class.new(account: new_account, base_contact: base_contact,
                              mergee_contact: mergee_contact).perform
        end.to raise_error('contact does not belong to the account')
      end
    end
  end
end
