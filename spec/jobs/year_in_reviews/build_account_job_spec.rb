require 'rails_helper'

RSpec.describe YearInReviews::BuildAccountJob do
  let(:account) { create(:account) }
  let!(:agent) { create(:user, account: account, role: :agent) }
  let!(:admin) { create(:user, account: account, role: :administrator) }
  let(:key) { "year_in_review_#{account.id}_2026" }

  it 'is queued on the low queue' do
    expect { described_class.perform_later(account, 2026) }.to have_enqueued_job(described_class).on_queue('low')
  end

  it 'stores a review in the ui settings of every member of the account' do
    create(:conversation, account: account, assignee: agent, created_at: Time.utc(2026, 3, 10, 14))
    outsider = create(:user)

    described_class.perform_now(account, 2026)

    expect(agent.reload.ui_settings[key]).to include('year' => 2026, 'total_conversations' => 1,
                                                     'busiest_day' => { 'date' => '2026-03-10', 'count' => 1 })
    expect(admin.reload.ui_settings[key]).to include('total_conversations' => 0)
    expect(outsider.reload.ui_settings).not_to have_key(key)
  end

  it 'keeps the other ui settings and replaces an earlier review' do
    agent.update!(ui_settings: { 'is_contact_sidebar_open' => true, key => { 'total_conversations' => 99 } })

    described_class.perform_now(account, 2026)

    expect(agent.reload.ui_settings).to include('is_contact_sidebar_open' => true)
    expect(agent.ui_settings[key]['total_conversations']).to eq(0)
  end

  it 'keeps the review of a different account apart' do
    other_account = create(:account)
    create(:account_user, account: other_account, user: agent)
    other_key = "year_in_review_#{other_account.id}_2026"
    agent.update!(ui_settings: { other_key => { 'total_conversations' => 5 } })

    described_class.perform_now(account, 2026)

    expect(agent.reload.ui_settings.keys).to include(key, other_key)
  end
end
