require 'rails_helper'

RSpec.describe CalendarHelper do
  let(:time) { Time.utc(2026, 12, 25, 11, 5) }

  it 'keeps the given format in other languages' do
    expect(helper.calendar_date(time, '%b %d, %Y')).to eq('Dec 25, 2026')
    expect(helper.calendar_date_with_time(time, '%b %d, %I:%M %p %Z')).to eq('Dec 25, 11:05 AM UTC')
  end

  it 'shows the Solar Hijri date in Persian' do
    I18n.with_locale(:fa) do
      expect(helper.calendar_date(time, '%b %d, %Y')).to eq('۴ دی ۱۴۰۵')
      expect(helper.calendar_date_with_time(time.in_time_zone('Asia/Tehran'), '%b %d, %I:%M %p %Z')).to eq('۴ دی ۱۴۰۵، ۱۴:۳۵ +0330')
    end
  end
end
