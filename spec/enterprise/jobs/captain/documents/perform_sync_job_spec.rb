require 'rails_helper'

RSpec.describe Captain::Documents::PerformSyncJob, type: :job do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:document) { create(:captain_document, assistant: assistant, account: account, status: :available) }

  def stub_lock(job)
    allow(job).to receive(:with_lock).and_yield
  end

  def stub_page_fetch(content: 'Updated content')
    fetch_result = Captain::Documents::SinglePageFetcher::Result.new(
      success: true,
      title: 'Updated title',
      content: content
    )
    fetcher = instance_double(Captain::Documents::SinglePageFetcher, fetch: fetch_result)
    allow(Captain::Documents::SinglePageFetcher).to receive(:new).and_return(fetcher)
  end

  def stub_page_fetch_failure
    fetcher = instance_double(Captain::Documents::SinglePageFetcher)
    allow(fetcher).to receive(:fetch).and_raise(StandardError, 'boom')
    allow(Captain::Documents::SinglePageFetcher).to receive(:new).and_return(fetcher)
  end

  context 'when auto-sync is turned off after the sync was scheduled' do
    before do
      account.enable_features!('captain_document_auto_sync')
      assistant.update!(feature_document_auto_sync: false)
    end

    it 'skips the scheduled sync' do
      job = described_class.new
      stub_lock(job)
      stub_page_fetch

      job.perform(document, scheduled: true)

      expect(Captain::Documents::SinglePageFetcher).not_to have_received(:new)
      expect(document.reload.content).not_to eq('Updated content')
    end

    it 'still runs a manual sync' do
      job = described_class.new
      stub_lock(job)
      stub_page_fetch

      job.perform(document)

      expect(document.reload.content).to eq('Updated content')
    end
  end

  it 'syncs the document content' do
    travel_to Time.zone.local(2026, 5, 18, 10, 0, 0) do
      job = described_class.new
      stub_lock(job)
      stub_page_fetch

      job.perform(document)

      expect(document.reload).to have_attributes(
        sync_status: 'synced',
        last_sync_attempted_at: Time.current,
        last_synced_at: Time.current,
        content: 'Updated content'
      )
    end
  end

  it 'marks unexpected failures as failed' do
    travel_to Time.zone.local(2026, 5, 18, 10, 0, 0) do
      job = described_class.new
      stub_lock(job)
      stub_page_fetch_failure

      expect { job.perform(document) }.to raise_error(StandardError, 'boom')

      expect(document.reload).to have_attributes(
        sync_status: 'failed',
        last_sync_error_code: 'sync_error',
        last_sync_attempted_at: Time.current
      )
    end
  end

  it 'does not try to sync a Markdown upload' do
    markdown_document = create(
      :captain_document,
      assistant: assistant,
      account: account,
      external_link: nil,
      markdown_content: '# Refund policy'
    )
    expect(Captain::Documents::SinglePageFetcher).not_to receive(:new)

    described_class.new.perform(markdown_document)
  end
end
