require 'rails_helper'

RSpec.describe Captain::AssistantStatsWindow do
  def dates(range, period = :current)
    window = described_class.new(range).public_send(period)
    [window.first.to_date, window.last.to_date].map(&:iso8601)
  end

  # Friday, 4 Dey 1405
  around { |example| travel_to(Time.utc(2026, 12, 25, 12)) { example.run } }

  it 'uses Gregorian months and weeks from Sunday' do
    expect(dates('this_month')).to eq(%w[2026-12-01 2026-12-25])
    expect(dates('this_month', :previous)).to eq(%w[2026-11-01 2026-11-25])
    expect(dates('last_month')).to eq(%w[2026-11-01 2026-11-30])
    expect(dates('last_month', :previous)).to eq(%w[2026-10-01 2026-10-31])
    expect(dates('this_week')).to eq(%w[2026-12-20 2026-12-25])
    expect(dates('last_week')).to eq(%w[2026-12-13 2026-12-19])
  end

  it 'ends the previous month before the current one starts' do
    travel_to(Time.utc(2026, 3, 31, 12))

    expect(dates('this_month', :previous)).to eq(%w[2026-02-01 2026-02-28])
  end

  context 'with a Persian viewer' do
    around { |example| I18n.with_locale(:fa) { example.run } }

    it 'uses Solar Hijri months and weeks from Saturday' do
      expect(dates('this_month')).to eq(%w[2026-12-22 2026-12-25])
      expect(dates('this_month', :previous)).to eq(%w[2026-11-22 2026-11-25])
      expect(dates('last_month')).to eq(%w[2026-11-22 2026-12-21])
      expect(dates('last_month', :previous)).to eq(%w[2026-10-23 2026-11-21])
      expect(dates('this_week')).to eq(%w[2026-12-19 2026-12-25])
      expect(dates('last_week')).to eq(%w[2026-12-12 2026-12-18])
    end
  end
end
