require 'rails_helper'

describe AccountBlobFinder do
  subject(:finder) { described_class.new(account) }

  let(:account) { create(:account) }
  let(:blob) { get_blob_for('spec/assets/avatar.png', 'image/png') }

  describe '#find_signed' do
    it 'returns an unattached blob' do
      expect(finder.find_signed(blob.signed_id)).to eq(blob)
    end

    it 'returns a blob attached to a record in the same account' do
      create(:contact, account: account).avatar.attach(blob)

      expect(finder.find_signed(blob.signed_id)).to eq(blob)
    end

    it 'returns nil for a blob attached to a record in another account' do
      create(:contact, account: create(:account)).avatar.attach(blob)

      expect(finder.find_signed(blob.signed_id)).to be_nil
    end

    it 'returns nil for a blob attached to a record outside any account' do
      create(:agent_bot).avatar.attach(blob)

      expect(finder.find_signed(blob.signed_id)).to be_nil
    end

    it 'returns nil for an invalid signed id' do
      expect(finder.find_signed('invalid')).to be_nil
    end
  end
end
