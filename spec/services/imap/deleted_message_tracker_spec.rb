require 'rails_helper'

RSpec.describe Imap::DeletedMessageTracker do
  let(:inbox) { create(:channel_email, :imap_email).inbox }
  let(:tracker) { described_class.new(inbox: inbox) }
  let(:deleted_id) { "deleted-#{SecureRandom.hex(4)}@example.com" }
  let(:kept_id) { "kept-#{SecureRandom.hex(4)}@example.com" }

  after do
    Redis::Alfred.delete(format(Redis::RedisKeys::IMAP_DELETED_MESSAGE, inbox_id: inbox.id, message_id_digest: Digest::SHA256.hexdigest(deleted_id)))
  end

  describe '#deleted_ids' do
    it 'returns only the source ids recorded as deleted' do
      tracker.record([deleted_id])

      expect(tracker.deleted_ids([deleted_id, kept_id])).to eq Set[deleted_id]
    end

    it 'returns an empty set without calling Redis when given no ids' do
      allow(Redis::Alfred).to receive(:pipelined)

      expect(tracker.deleted_ids([])).to eq Set.new
      expect(Redis::Alfred).not_to have_received(:pipelined)
    end
  end
end
