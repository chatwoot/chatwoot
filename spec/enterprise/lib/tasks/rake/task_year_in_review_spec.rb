require 'rails_helper'

load Rails.root.join('enterprise/lib/tasks/year_in_review.rake') unless Rake::Task.task_defined?('year_in_review:clean')

RSpec.describe Rake::Task do
  describe 'year_in_review:clean' do
    subject(:task) { described_class['year_in_review:clean'] }

    let(:paid_account) { create(:account, custom_attributes: { 'plan_name' => 'Startups' }) }
    let(:free_account) { create(:account, custom_attributes: { 'plan_name' => 'Hacker' }) }
    let(:user) { create(:user) }

    before do
      task.reenable
      InstallationConfig.where(name: 'CHATWOOT_CLOUD_PLANS').first_or_create(value: [{ 'name' => 'Hacker' }])
      user.update!(ui_settings: {
                     "year_in_review_#{paid_account.id}_2026" => { 'year' => 2026 },
                     "year_in_review_#{free_account.id}_2026" => { 'year' => 2026 },
                     "year_in_review_#{free_account.id}_2025" => { 'year' => 2025 },
                     'is_contact_sidebar_open' => true
                   })
    end

    it "removes only that year's reviews for accounts that aren't paid" do
      expect { task.invoke('2026') }.to output(/Removed 1 reviews for 2026/).to_stdout

      expect(user.reload.ui_settings.keys).to contain_exactly(
        "year_in_review_#{paid_account.id}_2026",
        "year_in_review_#{free_account.id}_2025",
        'is_contact_sidebar_open'
      )
    end
  end
end
