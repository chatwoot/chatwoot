require 'rails_helper'

RSpec.describe MessageFinder do
  let(:account) { create(:account) }
  let(:inbox) { create(:channel_twilio_sms, :with_voice, account: account).inbox }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:message_attributes) { { account: account, inbox: inbox, conversation: conversation, content_type: 'voice_call' } }
  let(:with_call) { create(:message, **message_attributes) }
  let(:without_call) { create(:message, **message_attributes) }
  let!(:call) { create(:call, account: account, inbox: inbox, conversation: conversation, contact: conversation.contact, message: with_call) }

  it 'returns the call data of a voice call message only when it has a call' do
    without_call

    payloads = described_class.new(conversation, {}).perform.map(&:push_event_data).index_by { |payload| payload[:id] }

    expect(payloads[with_call.id][:call]).to eq(call.reload.push_event_data)
    expect(payloads[without_call.id]).not_to have_key(:call)
  end
end
