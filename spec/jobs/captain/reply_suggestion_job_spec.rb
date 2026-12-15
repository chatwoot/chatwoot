require 'rails_helper'

RSpec.describe Captain::ReplySuggestionJob do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:service) { instance_double(Captain::ReplySuggestionService) }

  before do
    create(:inbox_member, user: user, inbox: conversation.inbox)
    allow(Captain::ReplySuggestionService).to receive(:new)
      .with(account: account, conversation_display_id: conversation.display_id, user: user).and_return(service)
    allow(ActionCable.server).to receive(:broadcast)
  end

  def perform
    described_class.perform_now(account: account, user: user, conversation_display_id: conversation.display_id, request_id: 'req-1')
  end

  describe 'storing the draft' do
    let(:store) { Captain::ReplyDraftStore.new(conversation: conversation, user: user) }

    def perform_for_message(message_id)
      described_class.perform_now(
        account: account, user: user, conversation_display_id: conversation.display_id, request_id: 'req-1', draft_customer_message_id: message_id
      )
    end

    it 'keeps the draft for the customer message it answers' do
      allow(service).to receive(:perform).and_return({ message: 'Here is how.', note_for_agent: 'Verify first.' })

      perform_for_message(42)

      expect(store.read(42)).to eq(status: 'ready', draft: { message: 'Here is how.', note_for_agent: 'Verify first.' })
    end

    it 'lets a failed draft be requested again' do
      allow(service).to receive(:perform).and_return({ error: 'Something went wrong' })
      store.start(42, 'req-1')

      perform_for_message(42)

      expect(store.read(42)).to be_nil
    end

    it 'does not bring back a draft the agent dismissed while it was being written' do
      allow(service).to receive(:perform).and_return({ message: 'Here is how.' })
      store.start(42, 'req-1')
      store.mark_handled(42)

      perform_for_message(42)

      expect(store.read(42)).to eq(status: 'handled')
    end
  end

  it 'broadcasts the draft directly to the requesting agent without enqueuing ActionCableBroadcastJob' do
    allow(service).to receive(:perform).and_return(
      {
        message: 'Here is how.',
        follow_up_context: { 'event_name' => 'reply_suggestion' },
        note_for_agent: 'Verify the billing status first.'
      }
    )

    expect { perform }.not_to have_enqueued_job(ActionCableBroadcastJob)
    expect(ActionCable.server).to have_received(:broadcast).with(
      user.pubsub_token,
      {
        event: described_class::EVENT_NAME,
        data: {
          account_id: account.id,
          conversation_id: conversation.display_id,
          request_id: 'req-1',
          message: 'Here is how.',
          follow_up_context: { 'event_name' => 'reply_suggestion' },
          note_for_agent: 'Verify the billing status first.'
        }
      }
    )
  end

  it 'broadcasts the reason when no reply is needed' do
    allow(service).to receive(:perform).and_return({ message: '', no_reply_reason: 'You already answered.' })

    perform

    expect(ActionCable.server).to have_received(:broadcast).with(
      user.pubsub_token,
      {
        event: described_class::EVENT_NAME,
        data: hash_including(message: '', no_reply_reason: 'You already answered.', request_id: 'req-1')
      }
    )
  end

  it 'reports an unexpected failure and still tells the agent' do
    allow(service).to receive(:perform).and_raise(StandardError, 'boom')
    tracker = instance_double(ChatwootExceptionTracker, capture_exception: true)
    allow(ChatwootExceptionTracker).to receive(:new).and_return(tracker)

    perform

    expect(ActionCable.server).to have_received(:broadcast).with(
      user.pubsub_token,
      {
        event: described_class::EVENT_NAME,
        data: hash_including(error: I18n.t('captain.reply_suggestion.failed'))
      }
    )
    expect(tracker).to have_received(:capture_exception)
  end

  it 'does not generate or disclose a draft if the agent lost access while queued' do
    user.inbox_members.destroy_all

    perform

    expect(Captain::ReplySuggestionService).not_to have_received(:new)
    expect(ActionCable.server).to have_received(:broadcast).with(
      user.pubsub_token,
      {
        event: described_class::EVENT_NAME,
        data: {
          account_id: account.id,
          conversation_id: conversation.display_id,
          request_id: 'req-1',
          error: I18n.t('captain.reply_suggestion.failed')
        }
      }
    )
  end

  it 'does not broadcast a draft if the agent lost access during generation' do
    allow(service).to receive(:perform) do
      user.inbox_members.destroy_all
      { message: 'Private reply', follow_up_context: { 'original_context' => 'Secret transcript' } }
    end

    perform

    expect(ActionCable.server).to have_received(:broadcast).with(
      user.pubsub_token,
      {
        event: described_class::EVENT_NAME,
        data: {
          account_id: account.id,
          conversation_id: conversation.display_id,
          request_id: 'req-1',
          error: I18n.t('captain.reply_suggestion.failed')
        }
      }
    )
  end
end
