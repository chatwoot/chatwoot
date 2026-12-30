require 'rails_helper'

RSpec.describe Captain::EmailVerification::PromptJob, type: :job do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, status: :pending) }
  let(:email) { "maya-#{SecureRandom.hex(4)}@example.com" }
  let(:box) { Captain::EmailVerification::Prompt.show(conversation: conversation, assistant: assistant, email: email) }

  def enter(code)
    box.update!(submitted_values: [{ name: 'code', value: code }])
    described_class.perform_now(box)
  end

  before do
    create(:captain_inbox, captain_assistant: assistant, inbox: inbox)
    account.enable_features!('captain_integration')
    Captain::EmailVerification::Code.new(conversation).store(email, '482913')
    allow(Captain::Conversation::ResponseBuilderJob).to receive(:perform_later)
  end

  it 'verifies the email with the right code, closes the box and gives the turn back to Captain' do
    enter('482913')

    expect(Captain::EmailVerification.new(conversation).verified_email).to eq(email)
    expect(box.reload).to have_attributes(content_type: 'text', content: "Email verified: #{email}")
    expect(box.content_attributes).to eq('display_type' => 'success', 'awaiting_reply' => true)
    expect(Captain::Conversation::ResponseBuilderJob).to have_received(:perform_later).with(conversation, assistant)
  end

  it 'shows the tries left after a wrong code and takes the typed code off the box' do
    enter('000000')

    expect(box.reload).to be_form
    expect(box.content_attributes).to include('error' => 'That code did not match. You have 4 tries left.')
    expect(box.content_attributes).not_to have_key('submitted_values')
    expect(Captain::Conversation::ResponseBuilderJob).not_to have_received(:perform_later)
  end

  it 'still verifies the right code after a wrong one' do
    enter('000000')
    enter('482913')

    expect(box.reload.content).to eq("Email verified: #{email}")
  end

  it 'closes the box when the last try is used up' do
    5.times { enter('000000') }

    expect(box.reload).to have_attributes(content_type: 'text', content: 'That code no longer works. Ask me to send a new one.')
    expect(Captain::EmailVerification.new(conversation).verified_email).to be_nil
  end

  it 'closes the box when the code has expired' do
    Redis::Alfred.delete(format(Redis::RedisKeys::CAPTAIN_EMAIL_VERIFICATION_CODE, conversation_id: conversation.id))

    enter('482913')

    expect(box.reload.content).to eq('That code no longer works. Ask me to send a new one.')
  end

  it 'verifies the email without a reply from Captain once an agent has taken over' do
    conversation.update!(status: :open)

    enter('482913')

    expect(box.reload.content).to eq("Email verified: #{email}")
    expect(box.content_attributes).to eq('display_type' => 'success')
    expect(Captain::Conversation::ResponseBuilderJob).not_to have_received(:perform_later)
  end
end
