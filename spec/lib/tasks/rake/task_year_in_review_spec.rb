require 'rake'
require 'rails_helper'

RSpec.describe Rake::Task do
  describe 'year_in_review:build' do
    subject(:task) { described_class['year_in_review:build'] }

    let!(:accounts) { create_list(:account, 2) }

    before do
      task.reenable
    end

    it 'enqueues one build job per account for the current year' do
      task.invoke

      accounts.each do |account|
        expect(YearInReviews::BuildAccountJob).to have_been_enqueued.with(account, 2026)
      end
    end

    it 'builds the year it is given' do
      task.invoke('2025')

      expect(YearInReviews::BuildAccountJob).to have_been_enqueued.with(accounts.first, 2025)
    end
  end
end
