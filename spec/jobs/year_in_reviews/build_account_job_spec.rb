require 'rails_helper'

RSpec.describe YearInReviews::BuildAccountJob do
  let(:account) { create(:account) }
  let!(:agent) { create(:user, account: account, role: :agent) }
  let!(:admin) { create(:user, account: account, role: :administrator) }

  def review_for(user)
    account.account_users.find_by(user: user).year_in_reviews.find_by(year: 2026)
  end

  it 'is queued on the low queue' do
    expect { described_class.perform_later(account, 2026) }.to have_enqueued_job(described_class).on_queue('low')
  end

  it 'stores a review for every member of the account' do
    create(:conversation, account: account, assignee: agent, created_at: Time.utc(2026, 3, 10, 14))
    outsider = create(:user)

    described_class.perform_now(account, 2026)

    expect(review_for(agent).data).to include('year' => 2026, 'total_conversations' => 1,
                                              'busiest_day' => { 'date' => '2026-03-10', 'count' => 1 })
    expect(review_for(admin).data).to include('total_conversations' => 0)
    expect(YearInReview.count).to eq(2)
    expect(outsider.account_users).to be_empty
  end

  it 'replaces an existing review when run again' do
    account.account_users.find_by(user: agent).year_in_reviews.create!(year: 2026, data: { total_conversations: 99 })

    described_class.perform_now(account, 2026)

    expect(YearInReview.where(year: 2026).count).to eq(2)
    expect(review_for(agent).data['total_conversations']).to eq(0)
  end
end
