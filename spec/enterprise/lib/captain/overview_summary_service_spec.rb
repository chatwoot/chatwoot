require 'rails_helper'

RSpec.describe Captain::OverviewSummaryService do
  let(:assistant) { create(:captain_assistant) }
  let(:period) { { label: 'this month', starts_on: Date.new(2026, 12, 22), ends_on: Date.new(2026, 12, 25) } }
  let(:service) { described_class.new(account: assistant.account, assistant: assistant, first_name: 'Sanaz', stats: {}, period: period) }

  it 'tells the model the period in the calendar of the viewer' do
    expect(service.send(:system_prompt)).to include('this month (December 22, 2026 to December 25, 2026)')

    I18n.with_locale(:fa) do
      expect(service.send(:system_prompt)).to include('this month (۱ دی ۱۴۰۵ to ۴ دی ۱۴۰۵)')
    end
  end
end
