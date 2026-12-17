require 'rails_helper'

RSpec.describe Note do
  describe 'validations' do
    it { is_expected.to validate_presence_of(:content) }
    it { is_expected.to validate_presence_of(:account_id) }
    it { is_expected.to validate_presence_of(:contact_id) }
  end

  describe 'associations' do
    it { is_expected.to belong_to(:account) }
    it { is_expected.to belong_to(:user).optional }
    it { is_expected.to belong_to(:contact) }
  end

  describe 'validates_factory' do
    it 'creates valid note object' do
      note = create(:note)
      expect(note.content).to eq 'Hey welcome to chatwoot'
    end
  end

  describe 'pinning' do
    let(:contact) { create(:contact) }
    let!(:pinned_notes) { create_list(:note, 3, contact: contact, pinned: true) }

    it 'pins up to three notes for a contact' do
      expect(contact.notes.where(pinned: true).count).to eq(3)
    end

    it 'rejects a fourth pinned note for the same contact' do
      note = create(:note, contact: contact)

      expect(note.update(pinned: true)).to be(false)
      expect(note.errors[:base]).to eq(['A contact can have up to 3 pinned notes'])
    end

    it 'allows pinning a note for another contact' do
      note = create(:note)

      expect(note.update(pinned: true)).to be(true)
    end

    it 'allows unpinning a note when three are pinned' do
      expect(pinned_notes.first.update(pinned: false)).to be(true)
    end

    it 'allows editing a pinned note when three are pinned' do
      expect(pinned_notes.first.update(content: 'Renews in March')).to be(true)
    end

    it 'keeps a pinned note valid when a contact merge moves it to a contact with three pinned notes' do
      note = create(:note, pinned: true)

      expect(note.update(contact_id: contact.id)).to be(true)
    end
  end
end
