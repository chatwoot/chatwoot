require 'rails_helper'

RSpec.describe Captain::AssistantOverviewSummaryService do
  let(:assistant) { create(:captain_assistant) }
  let(:service) { described_class.new(account: assistant.account, assistant: assistant, range: 'this_month') }

  before do
    allow(Captain::OutcomeTrackingHistory).to receive(:started_at).and_return(Time.zone.parse('2026-01-01'))
    travel_to Time.zone.parse('2026-12-25 12:00:00')
  end

  it 'gives the model ISO dates' do
    expect(service.send(:system_prompt)).to include('"starts_on": "2026-12-01"', '"ends_on": "2026-12-25"')
  end

  it 'gives the model Solar Hijri dates for a Persian viewer' do
    prompt = I18n.with_locale(:fa) { service.send(:system_prompt) }

    expect(prompt).to include('"starts_on": "۱ دی ۱۴۰۵"', '"ends_on": "۴ دی ۱۴۰۵"')
    expect(prompt).not_to include('2026-12')
  end
end
