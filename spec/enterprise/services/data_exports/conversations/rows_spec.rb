require 'rails_helper'

RSpec.describe DataExports::Conversations::Rows do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }

  it 'reads the applied SLA and disregards a quota handoff before Captain participated' do
    applied = create(:applied_sla, conversation: conversation, sla_policy: create(:sla_policy, account: account))
    create(:conversation_outcome, account: account, inbox: conversation.inbox, conversation: conversation,
                                  handoff_at: Time.current, handoff_reason_category: 'usage_limit')
    columns = %w[sla_policy_name sla_status last_captain_handoff_at]
    rows = described_class.new(account: account, columns: columns)
    expect(rows.for_ids([conversation.id])).to eq([{ 'sla_policy_name' => applied.sla_policy.name, 'sla_status' => 'active',
                                                     'last_captain_handoff_at' => nil }])
  end

  it 'exports the latest participating Captain handoff across episodes in UTC' do
    initial = create(:conversation_outcome, account: account, inbox: conversation.inbox, conversation: conversation,
                                            started_at: 4.days.ago, handoff_at: 3.days.ago, ended_at: 2.days.ago)
    latest = create(:conversation_outcome, account: account, assistant: initial.assistant, inbox: conversation.inbox, conversation: conversation,
                                           episode_trigger: 'reopen', started_at: 2.days.ago, first_captain_reply_at: 1.day.ago,
                                           handoff_at: Time.current, handoff_reason_category: 'usage_limit')
    rows = described_class.new(account: account, columns: ['last_captain_handoff_at']).for_ids([conversation.id])
    expect(rows).to eq([{ 'last_captain_handoff_at' => latest.reload.handoff_at.utc.iso8601(6) }])
  end
end
