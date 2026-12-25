import {
  startOfDay,
  subDays,
  endOfDay,
  subMonths,
  addMonths,
  subYears,
  addYears,
  startOfMonth,
  isSameMonth,
  setMonth,
  setYear,
  format,
  startOfWeek,
  endOfWeek,
  addWeeks,
  addDays,
  eachDayOfInterval,
  endOfMonth,
  isSameDay,
  isWithinInterval,
} from 'date-fns';
import {
  getDocumentLocale,
  isPersianLocale,
} from 'shared/helpers/localeHelper';
import {
  addJalaliMonths,
  formatJalaliMonthName,
  formatJalaliYear,
  getJalaliDay,
  getJalaliMonth,
  getJalaliMonthGrid,
  getJalaliMonthLength,
  getJalaliWeekLabels,
  getJalaliYear,
  isSameJalaliMonth,
  startOfJalaliMonth,
  fromJalali,
} from 'shared/helpers/jalaliDateHelper';

// Constants for calendar and date ranges
export const calendarWeeks = [
  { id: 1, label: 'M' },
  { id: 2, label: 'T' },
  { id: 3, label: 'W' },
  { id: 4, label: 'T' },
  { id: 5, label: 'F' },
  { id: 6, label: 'S' },
  { id: 7, label: 'S' },
];

export const dateRanges = [
  { label: 'DATE_PICKER.DATE_RANGE_OPTIONS.LAST_7_DAYS', value: 'last7days' },
  { label: 'DATE_PICKER.DATE_RANGE_OPTIONS.LAST_30_DAYS', value: 'last30days' },
  {
    label: 'DATE_PICKER.DATE_RANGE_OPTIONS.LAST_3_MONTHS',
    value: 'last3months',
    separator: true,
  },
  {
    label: 'DATE_PICKER.DATE_RANGE_OPTIONS.LAST_6_MONTHS',
    value: 'last6months',
  },
  { label: 'DATE_PICKER.DATE_RANGE_OPTIONS.LAST_YEAR', value: 'lastYear' },
  {
    label: 'DATE_PICKER.DATE_RANGE_OPTIONS.THIS_WEEK',
    value: 'thisWeek',
    separator: true,
  },
  {
    label: 'DATE_PICKER.DATE_RANGE_OPTIONS.MONTH_TO_DATE',
    value: 'monthToDate',
  },
  {
    label: 'DATE_PICKER.DATE_RANGE_OPTIONS.CUSTOM_RANGE',
    value: 'custom',
    separator: true,
  },
];

export const DATE_RANGE_TYPES = {
  LAST_7_DAYS: 'last7days',
  LAST_30_DAYS: 'last30days',
  LAST_3_MONTHS: 'last3months',
  LAST_6_MONTHS: 'last6months',
  LAST_YEAR: 'lastYear',
  THIS_WEEK: 'thisWeek',
  MONTH_TO_DATE: 'monthToDate',
  CUSTOM_RANGE: 'custom',
};

export const CALENDAR_TYPES = {
  START_CALENDAR: 'start',
  END_CALENDAR: 'end',
};

export const CALENDAR_PERIODS = {
  WEEK: 'week',
  MONTH: 'month',
  YEAR: 'year',
};

const resolveLocale = locale => locale || getDocumentLocale();

export const isJalaliCalendar = locale =>
  isPersianLocale(resolveLocale(locale));

// Utility functions for date operations
export const monthName = (currentDate, locale) =>
  isJalaliCalendar(locale)
    ? formatJalaliMonthName(currentDate)
    : format(currentDate, 'MMMM');

export const yearName = (currentDate, locale) =>
  isJalaliCalendar(locale)
    ? formatJalaliYear(currentDate)
    : format(currentDate, 'yyyy');

export const getCalendarWeekLabels = locale =>
  isJalaliCalendar(locale)
    ? getJalaliWeekLabels().map((label, index) => ({ id: index + 1, label }))
    : calendarWeeks;

export const getIntlDateFormatForLocale = (locale = getDocumentLocale()) => {
  if (isJalaliCalendar(locale)) return 'YYYY/MM/DD';
  const year = 2222;
  const month = 12;
  const day = 15;
  const date = new Date(year, month - 1, day);
  const formattedDate = new Intl.DateTimeFormat(navigator.language).format(
    date
  );
  return formattedDate
    .replace(`${year}`, 'yyyy')
    .replace(`${month}`, 'MM')
    .replace(`${day}`, 'dd');
};

// Calendar-aware month/year helpers. Persian switches the visible grid and
// navigation to the Solar Hijri calendar while selected values stay Gregorian
// Date objects, so reports and URL params keep their existing semantics.
export const startOfCalendarMonth = (date, locale) =>
  isJalaliCalendar(locale) ? startOfJalaliMonth(date) : startOfMonth(date);

export const addCalendarMonths = (date, amount, locale) =>
  isJalaliCalendar(locale)
    ? addJalaliMonths(date, amount)
    : addMonths(startOfMonth(date), amount);

export const isSameCalendarMonth = (first, second, locale) =>
  isJalaliCalendar(locale)
    ? isSameJalaliMonth(first, second)
    : isSameMonth(first, second);

export const getCalendarMonthIndex = (date, locale) =>
  isJalaliCalendar(locale) ? getJalaliMonth(date) - 1 : date.getMonth();

export const getCalendarYear = (date, locale) =>
  isJalaliCalendar(locale) ? getJalaliYear(date) : date.getFullYear();

export const setCalendarMonth = (date, monthIndex, locale) => {
  if (isJalaliCalendar(locale)) {
    return fromJalali({
      jy: getJalaliYear(date),
      jm: monthIndex + 1,
      jd: 1,
    });
  }
  return setMonth(startOfMonth(date), monthIndex);
};

export const setCalendarYear = (date, year, locale) => {
  if (isJalaliCalendar(locale)) {
    return fromJalali({ jy: year, jm: getJalaliMonth(date), jd: 1 });
  }
  return setYear(date, year);
};

export const formatCalendarYearLabel = (year, locale) =>
  isJalaliCalendar(locale)
    ? formatJalaliYear(fromJalali({ jy: year, jm: 1, jd: 1 }))
    : String(year);

// Utility functions for calendar operations
export const chunk = (array, size) =>
  Array.from({ length: Math.ceil(array.length / size) }, (_, index) =>
    array.slice(index * size, index * size + size)
  );

export const getWeeksForMonth = (date, weekStartsOn, locale) => {
  if (isJalaliCalendar(locale)) return getJalaliMonthGrid(date);
  const firstWeekDay = weekStartsOn ?? 1;
  const startOfTheMonth = startOfMonth(date);
  const startOfTheFirstWeek = startOfWeek(startOfTheMonth, {
    weekStartsOn: firstWeekDay,
  });
  const endOfTheLastWeek = addDays(startOfTheFirstWeek, 41); // Covering six weeks to fill the calendar
  return chunk(
    eachDayOfInterval({ start: startOfTheFirstWeek, end: endOfTheLastWeek }),
    7
  );
};

export const moveCalendarDate = (
  calendar,
  startCurrentDate,
  endCurrentDate,
  direction,
  period,
  locale
) => {
  const jalali = isJalaliCalendar(locale);
  const directionMultiplier = direction === 'prev' ? -1 : 1;

  if (jalali) {
    const amount =
      period === 'year' ? directionMultiplier * 12 : directionMultiplier;
    if (calendar === 'start') {
      return {
        start: addJalaliMonths(startCurrentDate, amount),
        end: endCurrentDate,
      };
    }
    return {
      start: startCurrentDate,
      end: addJalaliMonths(endCurrentDate, amount),
    };
  }

  const adjustFunctions = {
    month: { prev: subMonths, next: addMonths },
    year: { prev: subYears, next: addYears },
  };

  const adjust = adjustFunctions[period][direction];

  if (calendar === 'start') {
    const newStart = adjust(startCurrentDate, 1);
    return { start: newStart, end: endCurrentDate };
  }
  const newEnd = adjust(endCurrentDate, 1);
  return { start: startCurrentDate, end: newEnd };
};

// Date comparison functions
export const isToday = (currentDate, date) =>
  date.getDate() === currentDate.getDate() &&
  date.getMonth() === currentDate.getMonth() &&
  date.getFullYear() === currentDate.getFullYear();

export const isCurrentMonth = (day, referenceDate, locale) => {
  if (isJalaliCalendar(locale)) return isSameJalaliMonth(day, referenceDate);
  return isSameMonth(day, referenceDate);
};

export const isLastDayOfMonth = (day, locale) => {
  if (isJalaliCalendar(locale)) {
    return (
      getJalaliDay(day) ===
      getJalaliMonthLength(getJalaliYear(day), getJalaliMonth(day))
    );
  }
  const lastDay = endOfMonth(day);
  return day.getDate() === lastDay.getDate();
};

export const dayIsInRange = (date, startDate, endDate) => {
  if (!startDate || !endDate) {
    return false;
  }
  // Normalize dates to ignore time differences
  let startOfDayStart = startOfDay(startDate);
  let startOfDayEnd = startOfDay(endDate);
  // Swap if start is greater than end
  if (startOfDayStart > startOfDayEnd) {
    [startOfDayStart, startOfDayEnd] = [startOfDayEnd, startOfDayStart];
  }
  // Check if the date is within the interval or is the same as the start date
  return (
    isSameDay(date, startOfDayStart) ||
    isWithinInterval(date, {
      start: startOfDayStart,
      end: startOfDayEnd,
    })
  );
};

// Handling hovering states in date range pickers
export const isHoveringDayInRange = (
  day,
  startDate,
  endDate,
  hoveredEndDate
) => {
  if (endDate && hoveredEndDate && startDate <= hoveredEndDate) {
    // Ensure the start date is not after the hovered end date
    return isWithinInterval(day, { start: startDate, end: hoveredEndDate });
  }
  return false;
};

export const isHoveringNextDayInRange = (
  day,
  startDate,
  endDate,
  hoveredEndDate
) => {
  if (startDate && !endDate && hoveredEndDate) {
    // If a start date is selected, and we're hovering (but haven't clicked an end date yet)
    const nextDay = addDays(day, 1);
    return isWithinInterval(nextDay, { start: startDate, end: hoveredEndDate });
  }
  if (startDate && endDate) {
    // Normal range checking between selected start and end dates
    const nextDay = addDays(day, 1);
    return isWithinInterval(nextDay, { start: startDate, end: endDate });
  }
  return false;
};

// Week starts on Saturday in Iran and Monday for Gregorian selections.
export const getWeekStartsOn = locale => (isJalaliCalendar(locale) ? 6 : 1);

// Helper func to determine active date ranges based on user selection
export const getActiveDateRange = (range, currentDate, locale) => {
  const weekStartsOn = getWeekStartsOn(locale);
  const jalali = isJalaliCalendar(locale);
  const ranges = {
    last7days: () => ({
      start: startOfDay(subDays(currentDate, 6)),
      end: endOfDay(currentDate),
    }),
    last30days: () => ({
      start: startOfDay(subDays(currentDate, 29)),
      end: endOfDay(currentDate),
    }),
    last3months: () => ({
      start: startOfDay(subMonths(currentDate, 3)),
      end: endOfDay(currentDate),
    }),
    last6months: () => ({
      start: startOfDay(subMonths(currentDate, 6)),
      end: endOfDay(currentDate),
    }),
    lastYear: () => ({
      start: startOfDay(subMonths(currentDate, 12)),
      end: endOfDay(currentDate),
    }),
    thisWeek: () => ({
      start: startOfDay(startOfWeek(currentDate, { weekStartsOn })),
      end: endOfDay(currentDate),
    }),
    monthToDate: () => ({
      start: startOfDay(
        jalali ? startOfJalaliMonth(currentDate) : startOfMonth(currentDate)
      ),
      end: endOfDay(currentDate),
    }),
    custom: () => ({ start: currentDate, end: currentDate }),
  };

  return (
    ranges[range] || (() => ({ start: currentDate, end: currentDate }))
  )();
};

export const isNavigableRange = rangeType =>
  rangeType === DATE_RANGE_TYPES.MONTH_TO_DATE ||
  rangeType === DATE_RANGE_TYPES.THIS_WEEK;

const getWeekRangeAtOffset = (offset, currentDate, locale) => {
  const weekStartsOn = getWeekStartsOn(locale);
  if (offset === 0) {
    return {
      start: startOfDay(startOfWeek(currentDate, { weekStartsOn })),
      end: endOfDay(currentDate),
    };
  }
  const targetWeek = addWeeks(currentDate, offset);
  return {
    start: startOfDay(startOfWeek(targetWeek, { weekStartsOn })),
    end: endOfDay(endOfWeek(targetWeek, { weekStartsOn })),
  };
};

const getMonthRangeAtOffset = (offset, currentDate, locale) => {
  const jalali = isJalaliCalendar(locale);
  if (offset === 0) {
    return {
      start: startOfDay(
        jalali ? startOfJalaliMonth(currentDate) : startOfMonth(currentDate)
      ),
      end: endOfDay(currentDate),
    };
  }

  if (jalali) {
    const targetMonth = addJalaliMonths(currentDate, offset);
    return {
      start: startOfDay(targetMonth),
      end: endOfDay(subDays(addJalaliMonths(targetMonth, 1), 1)),
    };
  }

  const targetMonth = addMonths(currentDate, offset);
  return {
    start: startOfDay(startOfMonth(targetMonth)),
    end: endOfDay(endOfMonth(targetMonth)),
  };
};

export const getRangeAtOffset = (rangeType, offset, currentDate, locale) => {
  const referenceDate = currentDate || new Date();
  if (rangeType === DATE_RANGE_TYPES.THIS_WEEK) {
    return getWeekRangeAtOffset(offset, referenceDate, locale);
  }
  return getMonthRangeAtOffset(offset, referenceDate, locale);
};
