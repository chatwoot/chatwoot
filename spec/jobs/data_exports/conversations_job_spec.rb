require 'rails_helper'
require 'zip'

RSpec.describe DataExports::ConversationsJob do
  # Selection opens its own repeatable-read transaction, just as it does in Sidekiq.
  self.use_transactional_tests = false

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:history) { true }
  let(:options) do
    { 'schema_version' => 1, 'columns' => %w[conversation_display_id status], 'filters' => { 'statuses' => ['open'] },
      'include_message_history' => history }
  end
  let(:export) do
    account.data_exports.create!(data_type: 'conversations', name: 'Export', initiated_by: admin, export_options: options,
                                 active_run_id: SecureRandom.uuid)
  end
  let(:run_id) { export.active_run_id }

  after do
    users = account.users.to_a
    perform_enqueued_jobs(only: [ActiveRecord::DestroyAssociationAsyncJob, ActiveStorage::PurgeJob]) do
      account.conversations.destroy_all
      account.contacts.destroy_all
      account.inboxes.destroy_all
      account.destroy!
      users.each(&:destroy!)
    end
  end

  it 'recovers an interrupted dispatch and exports each message once across tied timestamps and page boundaries' do
    thread = create(:conversation, account: account)
    messages = %i[incoming outgoing activity template].map do |type|
      create(:message, account: account, conversation: thread, message_type: type, private: type == :outgoing, sender: admin,
                       created_at: thread.created_at)
    end
    stub_const('DataExports::Conversations::PageWriter::MESSAGE_LIMIT', 2)
    described_class.perform_now(export, run_id)
    first_page = DataExportBatch.for_run(export, run_id).sole
    2.times { described_class.perform_now(export, run_id, first_page.id) }
    expect(export.reload.processed_records).to eq(0)
    clear_enqueued_jobs
    travel 6.minutes do
      perform_enqueued_jobs(only: described_class) { Internal::RecoverDataExportsJob.perform_now }
    end
    expect(export.reload).to have_attributes(status: 'completed', total_records: 1, processed_records: 1)
    export.export_file.open do |file|
      Zip::File.open(file.path) do |zip|
        csv = CSV.parse(zip.read('conversations.csv').b.delete_prefix("\uFEFF".b), headers: true)
        expect(csv['conversation.display_id']).to eq([thread.display_id.to_s])
        transcript = zip.read('messages.jsonl').lines.map { |line| JSON.parse(line) }
        expect(transcript.pluck('message_id')).to eq(messages.map(&:id))
        expect(transcript.pluck('conversation_display_id').uniq).to eq([thread.display_id])
        expect(transcript.second.fetch('private')).to be true
      end
    end
    allow(AdministratorNotifications::AccountNotificationMailer).to receive(:delivery_method).and_return(:test)
    with_modified_env(FRONTEND_URL: 'https://app.example.com', SMTP_ADDRESS: 'smtp.example.com') do
      expect { perform_enqueued_jobs(only: DataExports::NotificationJob) }.to change { ActionMailer::Base.deliveries.size }.by(1)
    end
  end

  it 'fails the attempt without publishing a partial file when committed transcript data is missing' do
    create(:conversation, account: account)
    described_class.perform_now(export, run_id)
    batch = DataExportBatch.for_run(export, run_id).sole
    described_class.perform_now(export, run_id, batch.id)
    ActiveStorage::Blob.service.delete("#{batch.reload.storage_prefix}messages.jsonl")
    clear_enqueued_jobs
    perform_enqueued_jobs(only: described_class) { described_class.perform_later(export, run_id) }

    expect(export.reload).to be_failed
    expect(export.export_file).not_to be_attached
    expect(DataExports::CleanupJob).to have_been_enqueued.with(export.id, run_id)
  end

  it 'stops on permission loss between selection and publication' do
    create(:conversation, account: account)
    described_class.perform_now(export, run_id)
    account.account_users.find_by!(user: admin).update!(role: :agent)
    perform_enqueued_jobs(only: described_class)
    expect(export.reload).to be_failed
    expect(export.export_file).not_to be_attached
  end

  context 'without history' do
    let(:history) { false }

    it 'preserves the order across groups and adjusts the final total when a selected conversation disappears' do
      stub_const('DataExports::Conversations::BatchSelection::GROUP_SIZE', 1)
      conversations = (1..3).map { |offset| create(:conversation, account: account, created_at: offset.days.ago) }
      described_class.perform_now(export, run_id)
      conversations.second.destroy!
      clear_enqueued_jobs
      perform_enqueued_jobs(only: described_class) { described_class.perform_now(export, run_id) }
      expect(export.reload).to have_attributes(status: 'completed', total_records: 2, processed_records: 2)
      values = CSV.parse(export.export_file.download).drop(1).map(&:first)
      expect(values).to eq([conversations.last.display_id.to_s, conversations.first.display_id.to_s])
    end

    it 'evaluates filters again on same-entry retry and publishes a header for an empty result' do
      conversation = create(:conversation, account: account)
      described_class.perform_now(export, run_id)
      expect(export.reload.total_records).to eq(1)
      old_run = run_id
      export.update!(status: :failed)
      DataExports::Admission.new(account).retry!(export)
      conversation.update!(status: :resolved)
      described_class.perform_now(export, old_run)
      perform_enqueued_jobs(only: described_class) { described_class.perform_later(export, export.reload.active_run_id) }
      expect(export.reload).to have_attributes(status: 'completed', processed_records: 0, total_records: 0)
      expect(export.export_file.download).to eq("\uFEFFconversation.display_id,conversation.status\n".b)
    end
  end
end
