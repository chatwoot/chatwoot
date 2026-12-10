require 'rails_helper'
require 'timeout'

describe Webhooks::InstagramEventsJob do
  self.use_transactional_tests = false

  let(:accounts) { [] }
  let(:channels) { [] }
  let(:threads) { [] }
  let(:commenter_id) { SecureRandom.uuid }
  let(:comment_id) { SecureRandom.uuid }
  let!(:channel) { committed_channel(create_test_account) }
  let(:inbox) { channel.inbox }
  let!(:ready) { Queue.new }
  let!(:starts) { [Queue.new, Queue.new] }
  let!(:checks) { Queue.new }
  let!(:release) { Queue.new }

  before do
    connection = ActiveRecord::Base.connection
    raise 'Concurrency examples require PostgreSQL' unless connection.adapter_name == 'PostgreSQL'
    raise 'Concurrency examples require committed setup, without transactional fixtures' if connection.transaction_open?
  end

  after do
    threads.each { |thread| thread.kill if thread.alive? }
    threads.each(&:join)
    cleanup_test_accounts
  end

  def cleanup_test_accounts
    account_ids = accounts.map(&:id)
    # Every relation is restricted to accounts created by this example. Never truncate shared tables.
    [ReportingEvent, Message, Conversation].each do |model|
      model.where(account_id: account_ids).delete_all
    end
    cleanup_test_contacts(account_ids)
    Channel::Instagram.where(id: channels.map(&:id)).delete_all
    accounts.each(&:destroy!)
  end

  def cleanup_test_contacts(account_ids)
    ContactInbox.where(inbox_id: Inbox.where(account_id: account_ids).select(:id)).delete_all
    Contact.where(account_id: account_ids).delete_all
    Inbox.where(account_id: account_ids).delete_all
  end

  def create_test_account
    create(:account).tap { |account| accounts << account }
  end

  def committed_channel(account)
    create(:channel_instagram, account: account).tap do |channel|
      channels << channel
      contact = create(:contact, account: account)
      create(:contact_inbox, inbox: channel.inbox, contact: contact, source_id: commenter_id)
    end
  end

  def entries(target_channel, source_id)
    [{ 'id' => target_channel.instagram_id, 'changes' => [{ 'field' => 'comments', 'value' => {
      'id' => source_id, 'from' => { 'id' => commenter_id }, 'media' => { 'id' => 'concurrent-media' }, 'text' => 'Public comment'
    } }] }]
  end

  def ingest(target_channel, source_id)
    # Exercise the real job fallback used after Redis mutex retry exhaustion.
    described_class.new.process_without_lock(entries(target_channel, source_id))
  end

  def instrument_builders
    allow(Messages::Instagram::CommentBuilder).to receive(:new).and_wrap_original do |constructor, *args|
      constructor.call(*args).tap do |builder|
        instrument_start(builder)
        instrument_lookup(builder)
      end
    end
  end

  def instrument_start(builder)
    allow(builder).to receive(:perform).and_wrap_original do |perform|
      worker = Thread.current[:instagram_concurrency_worker]
      ready << [worker, ActiveRecord::Base.connection.select_value('SELECT pg_backend_pid()').to_i]
      starts.fetch(worker).pop
      perform.call
    end
  end

  def instrument_lookup(builder)
    allow(builder).to receive(:message_already_exists?).and_wrap_original do |lookup|
      result = lookup.call
      worker = Thread.current[:instagram_concurrency_worker]
      checks << [worker, result]
      release.pop if worker.zero?
      result
    end
  end

  def start_workers(comment_ids)
    comment_ids.each_with_index do |comment_id, worker|
      threads << Thread.new do
        Thread.current[:instagram_concurrency_worker] = worker
        ActiveRecord::Base.connection_pool.with_connection do
          ingest(Channel::Instagram.find(channel.id), comment_id)
        end
      end
    end
  end

  def wait_for_competition(pids)
    Timeout.timeout(10) do
      loop do
        return :second_lookup unless checks.empty?

        blockers = ActiveRecord::Base.connection.select_value("SELECT #{pids.fetch(0)} = ANY(pg_blocking_pids(#{pids.fetch(1)}))")
        return :postgres_lock if blockers

        Thread.pass
      end
    end
  end

  def race_comments(comment_ids)
    instrument_builders
    start_workers(comment_ids)
    Timeout.timeout(15) { coordinate_workers }
  ensure
    release << true
  end

  def coordinate_workers
    pids = Array.new(2) { ready.pop }.to_h
    expect(pids.fetch(0)).not_to eq(pids.fetch(1))
    starts.first << true
    expect(checks.pop).to eq([0, false])
    starts.last << true
    competition = wait_for_competition(pids)
    release << true
    threads.each(&:value)
    competition
  end

  it 'persists one message and one conversation for simultaneous delivery of the same comment' do
    expect(ChatwootExceptionTracker).not_to receive(:new)
    competition = race_comments([comment_id, comment_id])

    expect(inbox.messages.where(source_id: comment_id).count).to eq(1)
    expect(inbox.conversations.count).to eq(1)
    expect(competition).to eq(:postgres_lock)
  end

  it 'groups different simultaneous comments into one conversation for the same contact and media' do
    expect(ChatwootExceptionTracker).not_to receive(:new)
    competition = race_comments([comment_id, SecureRandom.uuid])

    expect(inbox.messages.incoming.count).to eq(2)
    expect(inbox.conversations.count).to eq(1)
    expect(competition).to eq(:postgres_lock)
  end

  it 'does not suppress an identical source identifier in another inbox or account' do
    same_account_channel = committed_channel(channel.account)
    other_account_channel = committed_channel(create_test_account)

    [channel, same_account_channel, other_account_channel].each do |target_channel|
      ingest(target_channel, comment_id)
      expect(target_channel.inbox.messages.where(source_id: comment_id).count).to eq(1)
      expect(target_channel.inbox.conversations.count).to eq(1)
    end
  end
end
