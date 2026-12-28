require 'rails_helper'

describe MessageTemplates::Template::AutoResolve do
  let(:account) { create(:account, settings: { auto_resolve_message: 'This conversation has been resolved automatically.' }) }
  let(:inbox) { create(:channel_instagram, account: account).inbox }

  it 'sends the auto-resolve message in an Instagram direct conversation' do
    conversation = create(:conversation, account: account, inbox: inbox)
    create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :incoming)

    expect { described_class.new(conversation: conversation).perform }.to change(conversation.messages.template, :count).by(1)
  end

  it 'does not post the auto-resolve message publicly on an Instagram comment' do
    conversation = create(:conversation, account: account, inbox: inbox,
                                         additional_attributes: { type: 'instagram_comment', instagram_media_id: 'media-1' })

    expect { described_class.new(conversation: conversation).perform }.not_to change(conversation.messages, :count)
  end
end
