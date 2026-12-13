require 'rails_helper'

RSpec.describe NotificationFinder do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:other_agent) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let(:account_user) { account.account_users.find_by(user: agent) }
  let(:notification_finder) { described_class.new(agent, account, {}) }
  let!(:assigned_conversation) { create(:conversation, account: account, inbox: inbox, assignee: agent) }
  let!(:reassigned_conversation) { create(:conversation, account: account, inbox: inbox, assignee: other_agent) }
  let!(:unassigned_conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:conversation_ids) { [assigned_conversation.id, reassigned_conversation.id, unassigned_conversation.id] }

  def accessible_ids
    notification_finder.accessible_conversation_ids(conversation_ids)
  end

  def assign_custom_role(permissions)
    account_user.update!(custom_role: create(:custom_role, account: account, permissions: permissions))
  end

  before do
    create(:inbox_member, user: agent, inbox: inbox)
    assign_custom_role(%w[conversation_participating_manage])
  end

  it 'returns only the conversations the custom role permits' do
    expect(accessible_ids).to contain_exactly(assigned_conversation.id)
  end

  it 'returns every inbox conversation when the custom role can manage all conversations' do
    account_user.custom_role.update!(permissions: %w[conversation_manage])

    expect(accessible_ids).to match_array(conversation_ids)
  end

  it 'returns unassigned conversations when the custom role manages them' do
    account_user.custom_role.update!(permissions: %w[conversation_unassigned_manage])

    expect(accessible_ids).to contain_exactly(assigned_conversation.id, unassigned_conversation.id)
  end

  it 'combines unassigned and participating conversations when the role has both permissions' do
    account_user.custom_role.update!(permissions: %w[conversation_unassigned_manage conversation_participating_manage])
    create(:conversation_participant, account: account, conversation: reassigned_conversation, user: agent)

    expect(accessible_ids).to match_array(conversation_ids)
  end

  it 'returns no conversations when the custom role has no conversation permissions' do
    account_user.custom_role.update!(permissions: %w[contact_manage])

    expect(accessible_ids).to be_empty
  end

  it 'still requires inbox or team access for conversations the custom role permits' do
    other_inbox_conversation = create(:conversation, account: account, inbox: create(:inbox, account: account), assignee: agent)

    expect(notification_finder.accessible_conversation_ids([other_inbox_conversation.id])).to be_empty
  end

  it 'keeps conversations reachable through a team' do
    team = create(:team, account: account)
    create(:team_member, team: team, user: agent)
    team_conversation = create(:conversation, account: account, inbox: create(:inbox, account: account), team: team, assignee: agent)

    expect(notification_finder.accessible_conversation_ids([team_conversation.id])).to contain_exactly(team_conversation.id)
  end

  it 'applies the custom role to an administrator who has one' do
    account_user.update!(role: :administrator)

    expect(accessible_ids).to contain_exactly(assigned_conversation.id)
  end

  it 'does not filter the unread count by the custom role' do
    [assigned_conversation, reassigned_conversation, unassigned_conversation].each do |conversation|
      create(:notification, account: account, user: agent, primary_actor: conversation)
    end

    expect(notification_finder.unread_count).to eq(3)
  end
end
