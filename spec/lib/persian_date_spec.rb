require 'rails_helper'

RSpec.describe PersianDate do
  # Official first days of the year: 1399, 1403 and 1408 are leap years, 1404 and 1407 are not.
  {
    1399 => '2020-03-20', 1400 => '2021-03-21', 1403 => '2024-03-20', 1404 => '2025-03-21',
    1405 => '2026-03-21', 1407 => '2028-03-20', 1408 => '2029-03-20', 1409 => '2030-03-21'
  }.each do |year, new_year|
    it "starts #{year} on #{new_year}" do
      expect(described_class.from_gregorian(Date.parse(new_year))).to eq([year, 1, 1])
      expect(described_class.from_gregorian(Date.parse(new_year) - 1).first(2)).to eq([year - 1, 12])
    end
  end

  it 'counts every day once, month after month' do
    days = (Date.new(2015, 3, 21)..Date.new(2035, 3, 20)).map { |date| described_class.from_gregorian(date) }

    expect(days).to eq(days.uniq.sort)
    months = days.group_by { |year, month, _day| [year, month] }
    expect(months).to all(satisfy { |(_year, month), dates| dates.map(&:last) == (1..dates.size).to_a && (month > 6 || dates.size == 31) })
    expect(months.size).to eq(240)
  end

  it 'writes the date with Persian month names and digits' do
    expect(described_class.format(Date.new(2025, 3, 20))).to eq('۳۰ اسفند ۱۴۰۳')
    expect(described_class.format(Time.utc(2026, 12, 25, 23, 0))).to eq('۴ دی ۱۴۰۵')
  end

  it 'uses the day of the time zone of the given time' do
    midnight = Time.utc(2025, 3, 20, 21, 0)

    expect(described_class.format(midnight)).to eq('۳۰ اسفند ۱۴۰۳')
    expect(described_class.format(midnight.in_time_zone('Asia/Tehran'))).to eq('۱ فروردین ۱۴۰۴')
  end
end
