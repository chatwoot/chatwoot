require 'rails_helper'

RSpec.describe YearInReviews::BuildAccountJob do
  let(:account) { create(:account) }
  let!(:agent) { create(:user, account: account, role: :agent) }
  let!(:admin) { create(:user, account: account, role: :administrator) }

  it 'is queued on the low queue' do
    expect { described_class.perform_later(account, 2026) }.to have_enqueued_job(described_class).on_queue('low')
  end

  it 'enqueues one build per member of the account' do
    outsider = create(:user)

    described_class.perform_now(account, 2026)

    expect(YearInReviews::BuildUserJob).to have_been_enqueued.with(account, agent, 2026)
    expect(YearInReviews::BuildUserJob).to have_been_enqueued.with(account, admin, 2026)
    expect(YearInReviews::BuildUserJob).not_to have_been_enqueued.with(account, outsider, 2026)
  end
end
