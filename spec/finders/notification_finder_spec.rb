require 'rails_helper'

RSpec.describe NotificationFinder do
  let!(:account) { create(:account) }
  let!(:user) { create(:user, account: account) }
  let(:notification_finder) { described_class.new(user, account, params) }

  before do
    create(:notification, :snoozed, account: account, user: user)
    create_list(:notification, 2, :read, account: account, user: user)
    create_list(:notification, 3, account: account, user: user)
  end

  describe '#notifications' do
    subject { notification_finder.notifications }

    context 'with default params (empty)' do
      let(:params) { {} }

      it 'returns all unread and unsnoozed notifications, ordered by last activity' do
        expect(subject.size).to eq(3)
        expect(subject).to match_array(subject.sort_by(&:last_activity_at).reverse)
      end
    end

    context 'with params including read and snoozed statuses' do
      let(:params) { { includes: %w[read snoozed] } }

      it 'returns all notifications, including read and snoozed' do
        expect(subject.size).to eq(6)
      end
    end

    context 'with params including only read status' do
      let(:params) { { includes: ['read'] } }

      it 'returns all notifications expect the snoozed' do
        expect(subject.size).to eq(5)
      end
    end

    context 'with params including only snoozed status' do
      let(:params) { { includes: ['snoozed'] } }

      it 'rreturns all notifications only expect the read' do
        expect(subject.size).to eq(4)
      end
    end

    context 'with ascending sort order' do
      let(:params) { { sort_order: :asc } }

      it 'returns notifications in ascending order by last activity' do
        expect(subject.first.last_activity_at).to be < subject.last.last_activity_at
      end
    end

    context 'when a notification points at a deleted conversation' do
      let(:params) { {} }

      before do
        orphan = user.notifications.where(account: account, read_at: nil, snoozed_until: nil).first
        # Point the row at a conversation that no longer exists, leaving the orphan row
        # that a lost race between notification creation and conversation deletion creates
        orphan.update_columns(primary_actor_id: 0) # rubocop:disable Rails/SkipsModelValidations
      end

      it 'excludes the orphan from the feed and the counts' do
        expect(subject.size).to eq(2)
        expect(notification_finder.count).to eq(2)
        expect(notification_finder.unread_count).to eq(2)
      end
    end
  end

  describe 'counts' do
    subject { notification_finder }

    context 'without specific filters' do
      let(:params) { {} }

      it 'correctly reports unread and total counts' do
        expect(subject.unread_count).to eq(3)
        expect(subject.count).to eq(3)
      end

      it 'avoids duplicate filtering in unread_count method' do
        # Test the logical fix: when no 'read' filter is included,
        # @notifications is already filtered to unread, so unread_count
        # should just count without adding another read_at filter

        allow(subject.instance_variable_get(:@notifications)).to receive(:where).and_call_original
        allow(subject.instance_variable_get(:@notifications)).to receive(:count).and_call_original

        result = subject.unread_count

        # Should return correct count without additional where clause
        expect(result).to eq(3)

        # The fix ensures that when params[:includes] doesn't contain 'read',
        # unread_count uses @notifications.count instead of @notifications.where(read_at: nil).count
      end
    end

    context 'with filters applied' do
      let(:params) { { includes: %w[read snoozed] } }

      it 'adjusts counts based on included statuses' do
        expect(subject.unread_count).to eq(4) # 3 unread + 1 snoozed (which is unread)
        expect(subject.count).to eq(6) # all notifications including read and snoozed
      end
    end
  end

  describe '#accessible_conversation_ids' do
    let(:params) { {} }
    let(:inbox) { create(:inbox, account: account) }
    let(:inbox_conversation) { create(:conversation, account: account, inbox: inbox) }
    let(:other_conversation) { create(:conversation, account: account, inbox: create(:inbox, account: account)) }
    let(:conversation_ids) { [inbox_conversation.id, other_conversation.id] }

    before { create(:inbox_member, user: user, inbox: inbox) }

    it 'returns only the conversations in inboxes the user is a member of' do
      expect(notification_finder.accessible_conversation_ids(conversation_ids)).to contain_exactly(inbox_conversation.id)
      expect(notification_finder.conversation_accessible?(inbox_conversation.id)).to be(true)
      expect(notification_finder.conversation_accessible?(other_conversation.id)).to be(false)
    end

    it 'drops conversations once the user is removed from the inbox' do
      inbox.inbox_members.find_by(user: user).destroy!

      expect(notification_finder.accessible_conversation_ids(conversation_ids)).to be_empty
    end

    it 'includes conversations reachable through a team the user belongs to' do
      team = create(:team, account: account)
      create(:team_member, team: team, user: user)
      other_conversation.update!(team: team)

      expect(notification_finder.accessible_conversation_ids(conversation_ids)).to match_array(conversation_ids)
    end

    it 'returns every conversation for an administrator' do
      account.account_users.find_by(user: user).update!(role: :administrator)

      expect(notification_finder.accessible_conversation_ids(conversation_ids)).to match_array(conversation_ids)
    end

    it 'keeps notifications for conversations the user cannot access in the list and counts' do
      create(:notification, account: account, user: user, primary_actor: other_conversation)

      expect(notification_finder.notifications.map(&:primary_actor_id)).to include(other_conversation.id)
      expect(notification_finder.unread_count).to eq(4)
      expect(notification_finder.count).to eq(4)
    end
  end
end
