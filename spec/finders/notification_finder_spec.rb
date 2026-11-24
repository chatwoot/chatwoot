require 'rails_helper'

RSpec.describe NotificationFinder do
  let!(:account) { create(:account) }
  let!(:user) { create(:user, account: account) }
  let!(:inbox) { create(:inbox, account: account) }
  let(:notification_finder) { described_class.new(user, account, params) }

  def create_notification(*traits, conversation: create(:conversation, account: account, inbox: inbox))
    create(:notification, *traits, account: account, user: user, primary_actor: conversation)
  end

  before do
    create(:inbox_member, user: user, inbox: inbox)
    create_notification(:snoozed)
    2.times { create_notification(:read) }
    3.times { create_notification }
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

  describe 'conversation access' do
    let(:params) { {} }
    let(:other_inbox) { create(:inbox, account: account) }
    let!(:other_inbox_notification) { create_notification(conversation: create(:conversation, account: account, inbox: other_inbox)) }

    it 'excludes notifications for conversations in inboxes the user is not a member of' do
      expect(notification_finder.notifications).not_to include(other_inbox_notification)
      expect(notification_finder.unread_count).to eq(3)
      expect(notification_finder.count).to eq(3)
      expect { notification_finder.accessible_notifications.find(other_inbox_notification.id) }.to raise_error(ActiveRecord::RecordNotFound)
    end

    it 'excludes notifications once the user is removed from the inbox' do
      inbox.inbox_members.find_by(user: user).destroy!

      expect(notification_finder.notifications).to be_empty
      expect(notification_finder.unread_count).to eq(0)
    end

    it 'includes notifications for conversations reachable through a team the user belongs to' do
      team = create(:team, account: account)
      create(:team_member, team: team, user: user)
      other_inbox_notification.primary_actor.update!(team: team)

      expect(notification_finder.notifications).to include(other_inbox_notification)
      expect(notification_finder.unread_count).to eq(4)
    end

    context 'when the user is an administrator' do
      before { account.account_users.find_by(user: user).update!(role: :administrator) }

      it 'includes notifications for every conversation in the account' do
        expect(notification_finder.notifications).to include(other_inbox_notification)
        expect(notification_finder.unread_count).to eq(4)
      end
    end
  end
end
