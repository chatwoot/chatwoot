# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AccountUser do
  include ActiveJob::TestHelper

  let!(:account_user) { create(:account_user) }
  let!(:inbox) { create(:inbox, account: account_user.account) }

  describe 'notification_settings' do
    it 'gets created with the right default settings' do
      expect(account_user.user.notification_settings).not_to be_nil

      expect(account_user.user.notification_settings.first.email_conversation_creation?).to be(false)
      expect(account_user.user.notification_settings.first.email_conversation_assignment?).to be(true)
    end
  end

  describe 'work preferences' do
    it 'allows turning off one of conversations or calls' do
      expect(account_user.update(accepts_calls: false)).to be(true)
    end

    it 'rejects turning off both conversations and calls' do
      expect(account_user.update(accepts_conversations: false, accepts_calls: false)).to be(false)
      expect(account_user.errors[:base]).to include('Receive conversations or Receive voice calls must stay on')
    end
  end

  describe 'permissions' do
    it 'returns the right permissions' do
      expect(account_user.permissions).to eq(['agent'])
    end

    it 'returns the right permissions for administrator' do
      account_user.administrator!
      expect(account_user.permissions).to eq(['administrator'])
    end
  end

  describe 'destroy call agent::destroy service' do
    it 'gets created with the right default settings' do
      create(:conversation, account: account_user.account, assignee: account_user.user, inbox: inbox)
      user = account_user.user

      expect(user.assigned_conversations.count).to eq(1)

      perform_enqueued_jobs do
        account_user.destroy!
      end

      expect(user.assigned_conversations.count).to eq(0)
    end
  end

  describe 'personal canned responses' do
    it 'removes the personal canned responses of the user from the account the user leaves' do
      user = account_user.user
      shared_response = create(:canned_response, account: account_user.account, created_by: user)
      create(:canned_response, account: account_user.account, visibility: :personal, created_by: user)
      response_in_other_account = create(:canned_response, visibility: :personal, created_by: user)

      account_user.destroy!

      expect(CannedResponse.all).to contain_exactly(shared_response, response_in_other_account)
    end

    it 'can still be removed once its account is deleted' do
      Account.where(id: account_user.account_id).delete_all

      described_class.find(account_user.id).destroy!

      expect(described_class.exists?(account_user.id)).to be(false)
    end
  end

  describe 'live update streams' do
    it 'notifies the open streams of the user when removed from the account' do
      expect { account_user.destroy! }
        .to have_broadcasted_to(RoomChannel.account_user_stream(account_user.account_id, account_user.user_id))
    end
  end

  describe 'filtered unread count invalidation' do
    let(:account) { create(:account) }
    let(:user) { create(:user) }
    let(:invalidator) { instance_double(Conversations::UnreadCounts::FilteredCountInvalidator, user_visibility_changed!: true) }

    before do
      allow(Conversations::UnreadCounts::FilteredCountInvalidator).to receive(:new).and_return(invalidator)
      allow(Rails.configuration.dispatcher).to receive(:dispatch)
    end

    it 'invalidates filtered counts when the user is added to an account' do
      create(:account_user, account: account, user: user)

      expect(invalidator).to have_received(:user_visibility_changed!).with(user_id: user.id)
    end

    it 'invalidates filtered counts when the user role changes' do
      account_user = create(:account_user, account: account, user: user)

      account_user.update!(role: :administrator)

      expect(invalidator).to have_received(:user_visibility_changed!).with(user_id: user.id).twice
      expect(Rails.configuration.dispatcher).to have_received(:dispatch).with(
        'account.cache_invalidated',
        kind_of(Time),
        account: account,
        cache_keys: account.cache_keys
      )
    end

    it 'invalidates filtered counts when the user is removed from an account' do
      account_user = create(:account_user, account: account, user: user)

      account_user.destroy!

      expect(invalidator).to have_received(:user_visibility_changed!).with(user_id: user.id).twice
    end
  end

  describe 'inbox cache invalidation' do
    it 'updates the inbox cache key when the role changes' do
      expect(account_user.account).to receive(:update_cache_key).with('inbox')
      account_user.update!(role: :administrator)
    end

    it 'does not update the inbox cache key when the role is unchanged' do
      expect(account_user.account).not_to receive(:update_cache_key)
      account_user.update!(availability: :busy)
    end
  end
end
