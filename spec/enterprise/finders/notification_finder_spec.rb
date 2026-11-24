require 'rails_helper'

RSpec.describe NotificationFinder do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:other_agent) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let(:notification_finder) { described_class.new(agent, account, {}) }
  let!(:assigned_notification) do
    create(:notification, account: account, user: agent, primary_actor: create(:conversation, account: account, inbox: inbox, assignee: agent))
  end
  let!(:reassigned_notification) do
    create(:notification, account: account, user: agent,
                          primary_actor: create(:conversation, account: account, inbox: inbox, assignee: other_agent))
  end

  before do
    create(:inbox_member, user: agent, inbox: inbox)
    account.account_users.find_by(user: agent).update!(
      custom_role: create(:custom_role, account: account, permissions: %w[conversation_participating_manage])
    )
  end

  it 'returns only notifications for conversations the custom role permits' do
    expect(notification_finder.notifications).to contain_exactly(assigned_notification)
    expect(notification_finder.unread_count).to eq(1)
  end

  it 'returns every inbox notification when the custom role can manage all conversations' do
    account.account_users.find_by(user: agent).custom_role.update!(permissions: %w[conversation_manage])

    expect(notification_finder.notifications).to contain_exactly(assigned_notification, reassigned_notification)
  end

  it 'keeps notifications for participating conversations when the role also manages unassigned conversations' do
    account.account_users.find_by(user: agent).custom_role.update!(
      permissions: %w[conversation_unassigned_manage conversation_participating_manage]
    )
    create(:conversation_participant, account: account, conversation: reassigned_notification.primary_actor, user: agent)

    expect(notification_finder.notifications).to contain_exactly(assigned_notification, reassigned_notification)
  end

  it 'keeps notifications for conversations reachable through a team' do
    team = create(:team, account: account)
    create(:team_member, team: team, user: agent)
    team_notification = create(:notification, account: account, user: agent,
                                              primary_actor: create(:conversation, account: account, team: team, assignee: agent))

    expect(notification_finder.notifications).to include(team_notification)
  end

  it 'applies the custom role to an administrator who has one' do
    account.account_users.find_by(user: agent).update!(role: :administrator)

    expect(notification_finder.notifications).to contain_exactly(assigned_notification)
  end
end
