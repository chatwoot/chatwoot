require 'rails_helper'

RSpec.describe ContactInbox do
  describe '#anonymous_caller?' do
    let(:twilio_inbox) { create(:channel_twilio_sms, :with_voice).inbox }

    it 'is true for an anonymous call source id on a Twilio inbox' do
      contact_inbox = create(:contact_inbox, inbox: twilio_inbox, source_id: "anonymous:CA#{SecureRandom.hex(16)}")

      expect(described_class.find(contact_inbox.id).anonymous_caller?).to be true
    end

    it 'does not load the inbox when the source id is not an anonymous call' do
      contact_inbox = described_class.find(create(:contact_inbox, source_id: 'visitor-source-id').id)

      expect(contact_inbox.anonymous_caller?).to be false
      expect(contact_inbox.association(:inbox)).not_to be_loaded
    end
  end
end
