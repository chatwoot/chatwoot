module CalendarHelper
  # The date in the Solar Hijri calendar on Persian pages, and in the given format in every other language.
  def calendar_date(time, format)
    I18n.locale == :fa ? PersianDate.format(time) : time.strftime(format)
  end

  def calendar_date_with_time(time, format)
    return time.strftime(format) unless I18n.locale == :fa

    "#{PersianDate.format(time)}، #{PersianDate.digits(time.strftime('%H:%M'))} #{time.zone}"
  end
end
