require 'rails_helper'

RSpec.describe Webhooks::TelegramEventsJob do
  subject(:job) { described_class.perform_later(params) }

  let!(:telegram_channel) { create(:channel_telegram) }
  let!(:params) { { :bot_token => telegram_channel.bot_token, 'telegram' => { test: 'test' } } }

  it 'enqueues the job' do
    expect { job }.to have_enqueued_job(described_class)
      .with(params)
      .on_queue('default')
  end

  context 'when invalid params' do
    it 'returns nil when no bot_token' do
      expect(described_class.perform_now({})).to be_nil
    end

    it 'logs a warning when channel is not found' do
      expect(Rails.logger).to receive(:warn).with('Telegram event discarded: Channel not found for bot_token: invalid')
      described_class.perform_now({ bot_token: 'invalid' })
    end
  end

  context 'when valid params' do
    it 'calls Telegram::IncomingMessageService' do
      process_service = double
      allow(Telegram::IncomingMessageService).to receive(:new).and_return(process_service)
      allow(process_service).to receive(:perform)
      expect(Telegram::IncomingMessageService).to receive(:new).with(inbox: telegram_channel.inbox,
                                                                     params: params['telegram'].with_indifferent_access)
      expect(process_service).to receive(:perform)
      described_class.perform_now(params.with_indifferent_access)
    end

    it 'logs a warning and does not process events if account is suspended' do
      account = telegram_channel.account
      account.update!(status: :suspended)

      process_service = double
      allow(Telegram::IncomingMessageService).to receive(:new).and_return(process_service)
      allow(process_service).to receive(:perform)

      expect(Rails.logger).to receive(:warn).with("Telegram event discarded: Account #{account.id} is not active for channel #{telegram_channel.id}")
      expect(Telegram::IncomingMessageService).not_to receive(:new)
      described_class.perform_now(params.with_indifferent_access)
    end
  end

  context 'when locking updates of one chat' do
    let(:process_service) { instance_double(Telegram::IncomingMessageService, perform: true) }
    let(:job_instance) { described_class.new }
    let(:mutex_key) { format(Redis::Alfred::TELEGRAM_MESSAGE_MUTEX, inbox_id: telegram_channel.inbox.id, chat_id: 42) }

    def update_params(telegram)
      { bot_token: telegram_channel.bot_token, telegram: telegram }.with_indifferent_access
    end

    before do
      allow(Telegram::IncomingMessageService).to receive(:new).and_return(process_service)
    end

    it 'locks a private message by chat id' do
      expect(job_instance).to receive(:with_lock).with(mutex_key, 3.seconds).and_yield
      expect(process_service).to receive(:perform)

      job_instance.perform(update_params(message: { message_id: 1, chat: { id: 42, type: 'private' }, from: { id: 42 } }))
    end

    it 'locks an outgoing business message by the client chat id, not by the sender id' do
      expect(job_instance).to receive(:with_lock).with(mutex_key, 3.seconds).and_yield

      job_instance.perform(update_params(business_message: { message_id: 1, business_connection_id: 'conn', chat: { id: 42, type: 'private' },
                                                             from: { id: 7 } }))
    end

    it 'locks an edited business message by chat id' do
      update_service = instance_double(Telegram::UpdateMessageService, perform: true)
      allow(Telegram::UpdateMessageService).to receive(:new).and_return(update_service)
      expect(job_instance).to receive(:with_lock).with(mutex_key, 3.seconds).and_yield
      expect(update_service).to receive(:perform)

      job_instance.perform(update_params(edited_business_message: { message_id: 1, chat: { id: 42 }, from: { id: 42 } }))
    end

    it 'locks a callback query by the chat of its message' do
      expect(job_instance).to receive(:with_lock).with(mutex_key, 3.seconds).and_yield

      job_instance.perform(update_params(callback_query: { id: 'cb', from: { id: 42 }, message: { chat: { id: 42 } } }))
    end

    it 'processes without a lock when the update has no chat' do
      expect(job_instance).not_to receive(:with_lock)
      expect(process_service).to receive(:perform)

      job_instance.perform(update_params(test: 'test'))
    end

    it 'processes the update when the lock retries are exhausted' do
      expect(process_service).to receive(:perform)

      job_instance.process_without_lock(update_params(message: { message_id: 1, chat: { id: 42, type: 'private' }, from: { id: 42 } }))
    end

    it 'retries instead of processing when another job holds the lock of the chat' do
      params = update_params(message: { message_id: 1, chat: { id: 42, type: 'private' }, from: { id: 42 } })
      Redis::LockManager.new.lock(mutex_key, 3.seconds)

      expect(process_service).not_to receive(:perform)
      expect { described_class.perform_now(params) }.to have_enqueued_job(described_class).with(params)
    ensure
      Redis::LockManager.new.unlock(mutex_key)
    end
  end

  context 'when update message params' do
    let!(:params) { { :bot_token => telegram_channel.bot_token, 'telegram' => { edited_message: 'test' } } }

    it 'calls Telegram::UpdateMessageService' do
      process_service = double
      allow(Telegram::UpdateMessageService).to receive(:new).and_return(process_service)
      allow(process_service).to receive(:perform)
      expect(Telegram::UpdateMessageService).to receive(:new).with(inbox: telegram_channel.inbox,
                                                                   params: params['telegram'].with_indifferent_access)
      expect(process_service).to receive(:perform)
      described_class.perform_now(params.with_indifferent_access)
    end
  end
end
