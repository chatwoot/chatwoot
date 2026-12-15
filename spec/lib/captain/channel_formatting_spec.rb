require 'rails_helper'

RSpec.describe Captain::ChannelFormatting do
  describe '.rule_for' do
    it 'lists the formats the channel can send and rules out headings' do
      inbox = create(:channel_api).inbox

      expect(described_class.rule_for(inbox)).to eq(
        'Format with only bold, italic. This channel cannot send headings or any other markdown, so write a section title as a bold line.'
      )
    end

    it 'asks for plain text on a channel that sends no formatting' do
      inbox = create(:channel_sms).inbox

      expect(described_class.rule_for(inbox)).to eq('Write plain text without markdown. This channel cannot send any formatting.')
    end

    it 'treats a Twilio WhatsApp inbox as WhatsApp, not as SMS' do
      inbox = create(:channel_twilio_sms, :whatsapp).inbox

      expect(described_class.rule_for(inbox)).to include('bulleted lists')
    end

    it 'lists the private note formats for a note, whatever the channel can send' do
      inbox = create(:channel_sms).inbox

      expect(described_class.rule_for(inbox, private_note: true)).to include(
        'Format with only bold, italic, inline code, links, strikethrough, bulleted lists, numbered lists, code blocks, block quotes.'
      )
    end
  end
end
