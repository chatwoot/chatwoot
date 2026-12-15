require 'rails_helper'

RSpec.describe DataExports::Storage do
  let(:primary) { ActiveStorage::Blob.service }
  let(:replica) { ActiveStorage::Service::DiskService.new(root: Dir.mktmpdir) }
  let(:mirror) { ActiveStorage::Service::MirrorService.new(primary: primary, mirrors: [replica]) }

  after { FileUtils.remove_entry(replica.root) }

  it 'rejects a public primary or replica, including nested mirrors' do
    inner = ActiveStorage::Service::MirrorService.new(primary: primary, mirrors: [mirror])
    expect(described_class.private?(inner)).to be(true)
    allow(replica).to receive(:public?).and_return(true)
    expect(described_class.private?(inner)).to be(false)
    allow(replica).to receive(:public?).and_return(false)
    allow(primary).to receive(:public?).and_return(true)
    expect(described_class.private?(inner)).to be(false)
  end

  it 'reads and cleans transient pages through the primary without a later mirror job' do
    allow(ActiveStorage::Blob).to receive(:service).and_return(mirror)
    export = DataExport.new(id: 19)
    staging = DataExports::Staging.new(export, 'run')
    prefix = staging.new_prefix(DataExportBatch.new(group_position: 0, page_position: 0))
    expect { staging.upload(prefix, :conversations, StringIO.new('private')) }.not_to have_enqueued_job(ActiveStorage::MirrorJob)
    expect { |block| staging.download(prefix, :conversations, &block) }.to yield_with_args('private')
    expect(replica.exist?("#{prefix}conversations.csv")).to be(false)
    staging.purge_run!
    expect(primary.exist?("#{prefix}conversations.csv")).to be(false)
  end
end
