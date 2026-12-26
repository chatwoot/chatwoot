# Solar Hijri (Shamsi) dates for pages and emails in Persian.
# The 33-year leap rule used here matches the official calendar until March 2124.
module PersianDate
  MONTHS = %w[فروردین اردیبهشت خرداد تیر مرداد شهریور مهر آبان آذر دی بهمن اسفند].freeze
  EPOCH_JD = 1_948_320

  module_function

  # «۴ دی ۱۴۰۵»
  def format(date)
    year, month, day = from_gregorian(date)
    digits("#{day} #{MONTHS[month - 1]} #{year}")
  end

  def digits(text)
    text.tr('0-9', '۰-۹')
  end

  def from_gregorian(date)
    jd = date.to_date.jd
    year = 1 + (((33 * (jd - EPOCH_JD)) + 3) / 12_053)
    year -= 1 if jd < new_year_jd(year)
    day_of_year = jd - new_year_jd(year)
    return [year, (day_of_year / 31) + 1, (day_of_year % 31) + 1] if day_of_year < 186

    [year, ((day_of_year - 186) / 30) + 7, ((day_of_year - 186) % 30) + 1]
  end

  def new_year_jd(year)
    EPOCH_JD + (365 * (year - 1)) + (((8 * year) + 21) / 33)
  end
end
