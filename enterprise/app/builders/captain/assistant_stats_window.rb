# Resolves the current and previous comparison windows for Captain assistant
# stats. `range` is either a day count ('7', '30', '90') or a named period
# (calendar weeks or months). The previous window mirrors the current one: the
# preceding N days for day ranges, or the preceding month for month ranges.
# `timezone_offset` is the viewer's UTC offset in hours (as the reports API sends
# it), so month/day boundaries anchor to the viewer's day rather than UTC.
#
# Shared by Captain::AssistantStatsBuilder (which needs both windows) and
# Captain::AssistantDrilldownBuilder (which drills into the current window), so a
# drilldown always covers exactly the rows its stat card counted.
class Captain::AssistantStatsWindow
  include TimezoneHelper

  DEFAULT_RANGE = '7'.freeze
  ALLOWED_RANGES = %w[7 30 90 this_week last_week this_month last_month].freeze

  attr_reader :range, :timezone

  def initialize(range = DEFAULT_RANGE, timezone_offset = nil)
    @range = ALLOWED_RANGES.include?(range.to_s) ? range.to_s : DEFAULT_RANGE
    offset = Float(timezone_offset, exception: false) if timezone_offset.present?
    @timezone = timezone_name_from_offset(offset) if offset
    @timezone_offset_valid = timezone_offset.blank? || @timezone.present?
    @timezone ||= Time.zone.name
  end

  def timezone_offset_valid?
    @timezone_offset_valid
  end

  def current
    resolved_ranges[:current]
  end

  def previous
    resolved_ranges[:previous]
  end

  # Persian weeks start on Saturday.
  def week_start
    persian? ? :saturday : :sunday
  end

  # Human-readable description of the period the current window covers, for
  # grounding the LLM summary in real dates.
  def period
    { label: period_label, starts_on: current.first.to_date, ends_on: current.last.to_date }
  end

  private

  def resolved_ranges
    @resolved_ranges ||= case range
                         when 'this_month' then this_month_ranges
                         when 'last_month' then last_month_ranges
                         when 'this_week' then this_week_ranges
                         when 'last_week' then last_week_ranges
                         else day_ranges
                         end
  end

  # Current time anchored to the viewer's timezone, so calendar boundaries land on
  # the viewer's day instead of UTC's.
  def now
    @now ||= Time.current.in_time_zone(timezone)
  end

  def this_month_ranges
    start = beginning_of_month(now)
    elapsed = now - start
    previous_start = beginning_of_month(start - 1.day)
    # Clamp to the previous month's end so a longer current month can't pull the
    # comparison window into the current month and double-count its rows.
    previous_end = [previous_start + elapsed, (start - 1.day).end_of_day].min
    { current: start..now, previous: previous_start..previous_end }
  end

  def last_month_ranges
    last_day = beginning_of_month(now) - 1.day
    start = beginning_of_month(last_day)
    previous_last_day = start - 1.day
    { current: start..last_day.end_of_day, previous: beginning_of_month(previous_last_day)..previous_last_day.end_of_day }
  end

  # The month of the viewer's calendar: Solar Hijri in Persian and Gregorian in every other language.
  def beginning_of_month(time)
    return time.beginning_of_month unless persian?

    time.beginning_of_day - (PersianDate.from_gregorian(time).last - 1).days
  end

  def persian?
    I18n.locale == :fa
  end

  def day_ranges
    days = range.to_i
    { current: (now - days.days)..now, previous: (now - (2 * days).days)..(now - days.days) }
  end

  def this_week_ranges
    start = now.beginning_of_week(week_start)
    { current: start..now, previous: (start - 1.week)..(now - 1.week) }
  end

  def last_week_ranges
    start = now.beginning_of_week(week_start) - 1.week
    previous_start = start - 1.week
    { current: start..start.end_of_week(week_start), previous: previous_start..previous_start.end_of_week(week_start) }
  end

  def period_label
    {
      'this_week' => 'this week', 'last_week' => 'last week',
      'this_month' => 'this month', 'last_month' => 'last month'
    }[range] || "the last #{range.to_i} days"
  end
end
