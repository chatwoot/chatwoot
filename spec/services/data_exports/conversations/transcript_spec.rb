require 'rails_helper'

RSpec.describe DataExports::Conversations::Transcript do
  it 'preserves private notes and activities and strips deleted bodies and attachment metadata' do
    message = create(:message, :with_attachment, message_type: :outgoing, private: true, content: "a\nb")
    expect(described_class.record(message, 19)).to include(private: true, content: "a\nb", conversation_display_id: 19,
                                                           attachments: [{ name: 'avatar.png', type: 'image' }])
    message.assign_attributes(deleted: true, message_type: :activity, sender: nil)
    expect(described_class.record(message,
                                  19)).to include(message_type: 'activity', deleted: true, content: nil, details: {}, attachments: [], sender: nil)
  end

  it 'projects only display fields from structured messages' do
    message = build(:message, content_type: 'cards', content_attributes: { items: [{ title: 'Offer', storage_key: 'hidden' }], secret: 'hidden' })
    expect(described_class.details(message)).to eq('items' => [{ 'title' => 'Offer' }])
  end
end
