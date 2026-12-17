# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ContactInbox do
  describe 'verified sessions' do
    let(:contact) { create(:contact) }
    let(:inbox) { create(:inbox, account: contact.account) }
    let!(:token_session) { create(:contact_inbox, contact: contact, inbox: inbox, verified_identifier: 'user-1') }
    let!(:hmac_session) { create(:contact_inbox, contact: contact, inbox: inbox, hmac_verified: true) }

    before do
      create(:contact_inbox, contact: contact, inbox: inbox)
      create(:contact_inbox, contact: contact, inbox: inbox, verified_identifier: 'user-2')
      create(:contact_inbox, inbox: inbox, verified_identifier: 'user-1', hmac_verified: true)
    end

    def expect_verified(*sessions)
      expect(described_class.verified_for(contact)).to match_array(sessions)
      expect(contact.contact_inboxes.reload.select(&:verified?)).to match_array(sessions)
    end

    def verify_identifier(identifier)
      contact.assign_verified_attributes({ identifier: identifier }, source: 'jwt')
      contact.save!
    end

    it 'counts HMAC sessions on a contact that no token identified' do
      contact.update!(identifier: 'user-1')

      expect_verified(hmac_session)
    end

    it 'counts only sessions that proved the identifier on a token identified contact' do
      verify_identifier('user-1')

      expect_verified(token_session)
    end

    it 'stops counting token sessions when the identifier changes' do
      verify_identifier('user-1')
      contact.update!(identifier: 'crm-9981')

      expect_verified(hmac_session)
    end

    it 'uses the HMAC flag when the contact is already deleted' do
      contact.delete

      expect(described_class.find(hmac_session.id)).to be_verified
      expect(described_class.find(token_session.id)).not_to be_verified
    end

    it 'does not load the contact of a session that holds no proof' do
      session = described_class.find(create(:contact_inbox, contact: contact, inbox: inbox).id)

      expect(session).not_to be_verified
      expect(session.association(:contact)).not_to be_loaded
    end

    it 'sends the computed answer and not the proven identifier in JSON' do
      verify_identifier('user-1')

      expect(described_class.find(token_session.id).as_json).to include('id' => token_session.id, 'hmac_verified' => true)
      expect(described_class.find(hmac_session.id).as_json).to include('hmac_verified' => false)
      expect(token_session.as_json).not_to have_key('verified_identifier')
    end
  end

  describe 'pubsub_token' do
    let(:contact_inbox) { create(:contact_inbox) }

    it 'gets created on object create' do
      obj = contact_inbox
      expect(obj.pubsub_token).not_to be_nil
    end

    it 'does not get updated on object update' do
      obj = contact_inbox
      old_token = obj.pubsub_token
      obj.update(source_id: '234234323')
      expect(obj.pubsub_token).to eq(old_token)
    end

    it 'backfills pubsub_token on call for older objects' do
      obj = create(:contact_inbox)
      # to replicate an object with out pubsub_token
      # rubocop:disable Rails/SkipsModelValidations
      obj.update_column(:pubsub_token, nil)
      # rubocop:enable Rails/SkipsModelValidations

      obj.reload

      # ensure the column is nil in database
      expect(described_class.where(id: obj.id).pick(:pubsub_token)).to be_nil

      new_token = obj.pubsub_token
      obj.update(source_id: '234234323')
      # the generated token shoul be persisted in db
      expect(obj.pubsub_token).to eq(new_token)
    end
  end

  describe 'validations' do
    context 'when source_id' do
      it 'allows source_id longer than 255 characters for channels without format restrictions' do
        long_source_id = 'a' * 300
        email_inbox = create(:inbox, channel: create(:channel_email))
        contact = create(:contact, account: email_inbox.account)
        contact_inbox = build(:contact_inbox, contact: contact, inbox: email_inbox, source_id: long_source_id)

        expect(contact_inbox.valid?).to be(true)
        expect { contact_inbox.save! }.not_to raise_error
        expect(contact_inbox.reload.source_id).to eq(long_source_id)
        expect(contact_inbox.source_id.length).to eq(300)
      end

      it 'validates whatsapp channel source_id' do
        whatsapp_inbox = create(:channel_whatsapp, sync_templates: false, validate_provider_config: false).inbox
        contact = create(:contact)
        valid_source_id = build(:contact_inbox, contact: contact, inbox: whatsapp_inbox, source_id: '1234567890')
        valid_bsuid_source_id = build(:contact_inbox, contact: contact, inbox: whatsapp_inbox, source_id: 'IN.2081978709342942')
        valid_parent_bsuid_source_id = build(:contact_inbox, contact: contact, inbox: whatsapp_inbox, source_id: 'IN.ENT.9081726354')
        ci_character_in_source_id = build(:contact_inbox, contact: contact, inbox: whatsapp_inbox, source_id: '1234567890aaa')
        ci_plus_in_source_id = build(:contact_inbox, contact: contact, inbox: whatsapp_inbox, source_id: '+1234567890')
        expect(valid_source_id.valid?).to be(true)
        expect(valid_bsuid_source_id.valid?).to be(true)
        expect(valid_parent_bsuid_source_id.valid?).to be(true)
        expect(ci_character_in_source_id.valid?).to be(false)
        expect(ci_character_in_source_id.errors.full_messages).to eq(
          ["Source invalid source id for whatsapp inbox. valid Regex #{RegexHelper::WHATSAPP_CHANNEL_REGEX}"]
        )
        expect(ci_plus_in_source_id.valid?).to be(false)
        expect(ci_plus_in_source_id.errors.full_messages).to eq(
          ["Source invalid source id for whatsapp inbox. valid Regex #{RegexHelper::WHATSAPP_CHANNEL_REGEX}"]
        )
      end

      it 'validates twilio sms channel source_id' do
        twilio_sms_inbox = create(:channel_twilio_sms).inbox
        contact = create(:contact)
        valid_source_id = build(:contact_inbox, contact: contact, inbox: twilio_sms_inbox, source_id: '+1234567890')
        ci_character_in_source_id = build(:contact_inbox, contact: contact, inbox: twilio_sms_inbox, source_id: '+1234567890aaa')
        ci_without_plus_in_source_id = build(:contact_inbox, contact: contact, inbox: twilio_sms_inbox, source_id: '1234567890')
        expect(valid_source_id.valid?).to be(true)
        expect(ci_character_in_source_id.valid?).to be(false)
        expect(ci_character_in_source_id.errors.full_messages).to eq(
          ["Source invalid source id for twilio sms inbox. valid Regex #{RegexHelper::TWILIO_CHANNEL_SMS_REGEX}"]
        )
        expect(ci_without_plus_in_source_id.valid?).to be(false)
        expect(ci_without_plus_in_source_id.errors.full_messages).to eq(
          ["Source invalid source id for twilio sms inbox. valid Regex #{RegexHelper::TWILIO_CHANNEL_SMS_REGEX}"]
        )
      end

      it 'validates twilio whatsapp channel source_id' do
        twilio_whatsapp_inbox = create(:channel_twilio_sms, medium: :whatsapp).inbox
        contact = create(:contact)
        valid_source_id = build(:contact_inbox, contact: contact, inbox: twilio_whatsapp_inbox, source_id: 'whatsapp:+1234567890')
        valid_bsuid_source_id = build(:contact_inbox, contact: contact, inbox: twilio_whatsapp_inbox, source_id: 'whatsapp:IN.2081978709342942')
        valid_parent_bsuid_source_id = build(:contact_inbox, contact: contact, inbox: twilio_whatsapp_inbox, source_id: 'whatsapp:IN.ENT.9081726354')
        ci_character_in_source_id = build(:contact_inbox, contact: contact, inbox: twilio_whatsapp_inbox, source_id: 'whatsapp:+1234567890aaa')
        ci_without_plus_in_source_id = build(:contact_inbox, contact: contact, inbox: twilio_whatsapp_inbox, source_id: 'whatsapp:1234567890')
        expect(valid_source_id.valid?).to be(true)
        expect(valid_bsuid_source_id.valid?).to be(true)
        expect(valid_parent_bsuid_source_id.valid?).to be(true)
        expect(ci_character_in_source_id.valid?).to be(false)
        expect(ci_character_in_source_id.errors.full_messages).to eq(
          ["Source invalid source id for twilio whatsapp inbox. valid Regex #{RegexHelper::TWILIO_CHANNEL_WHATSAPP_REGEX}"]
        )
        expect(ci_without_plus_in_source_id.valid?).to be(false)
        expect(ci_without_plus_in_source_id.errors.full_messages).to eq(
          ["Source invalid source id for twilio whatsapp inbox. valid Regex #{RegexHelper::TWILIO_CHANNEL_WHATSAPP_REGEX}"]
        )
      end

      it 'rejects whatsapp BSUID source_id values longer than 128 alphanumeric characters' do
        whatsapp_inbox = create(:channel_whatsapp, sync_templates: false, validate_provider_config: false).inbox
        contact = create(:contact)
        contact_inbox = build(:contact_inbox, contact: contact, inbox: whatsapp_inbox, source_id: "IN.#{'1' * 129}")

        expect(contact_inbox.valid?).to be(false)
      end

      it 'rejects twilio whatsapp parent BSUID source_id values longer than 128 alphanumeric characters' do
        twilio_whatsapp_inbox = create(:channel_twilio_sms, medium: :whatsapp).inbox
        contact = create(:contact)
        contact_inbox = build(:contact_inbox, contact: contact, inbox: twilio_whatsapp_inbox,
                                              source_id: "whatsapp:IN.ENT.#{'1' * 129}")

        expect(contact_inbox.valid?).to be(false)
      end
    end
  end
end
