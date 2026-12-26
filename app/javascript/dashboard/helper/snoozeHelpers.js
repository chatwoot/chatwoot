import {
  getUnixTime,
  add,
  addDays,
  endOfDay,
  startOfWeek,
  addWeeks,
  differenceInCalendarMonths,
  isMonday,
  isSameDay,
  isToday,
  lightFormat,
  set,
  setHours,
  setMinutes,
  setSeconds,
} from 'date-fns';
import { format, isPersian, isSameYear } from 'shared/helpers/calendar';
import {
  addMonths,
  getYear,
  MONTH_NAMES,
  parsePersianDate,
  startOfMonth,
  weekStartsOn,
} from 'dashboard/helper/calendarMonths';
import wootConstants from 'dashboard/constants/globals';
import {
  generateDateSuggestions,
  parseDateFromText,
  UNIT_MAP,
} from '@chatwoot/natural-date';

const SNOOZE_OPTIONS = wootConstants.SNOOZE_OPTIONS;

// The working week starts on Saturday for Persian and on Monday otherwise.
export const findStartOfNextWeek = currentDate => {
  if (isPersian()) {
    return startOfWeek(addWeeks(currentDate, 1), {
      weekStartsOn: weekStartsOn(),
    });
  }
  const startOfNextWeek = startOfWeek(addWeeks(currentDate, 1));
  return isMonday(startOfNextWeek)
    ? startOfNextWeek
    : add(startOfNextWeek, {
        days: (8 - startOfNextWeek.getDay()) % 7,
      });
};

export const findStartOfNextMonth = currentDate => {
  const startOfNextMonth = startOfMonth(addMonths(currentDate, 1));
  return startOfWeek(addDays(startOfNextMonth, 6), {
    weekStartsOn: weekStartsOn(),
  });
};

export const findNextDay = currentDate => add(currentDate, { days: 1 });

export const setHoursToNine = date =>
  setSeconds(setMinutes(setHours(date, 9), 0), 0);

const SNOOZE_RESOLVERS = {
  [SNOOZE_OPTIONS.AN_HOUR_FROM_NOW]: d => add(d, { hours: 1 }),
  [SNOOZE_OPTIONS.UNTIL_TOMORROW]: d => setHoursToNine(findNextDay(d)),
  [SNOOZE_OPTIONS.UNTIL_NEXT_WEEK]: d => setHoursToNine(findStartOfNextWeek(d)),
  [SNOOZE_OPTIONS.UNTIL_NEXT_MONTH]: d =>
    setHoursToNine(findStartOfNextMonth(d)),
};

export const findSnoozeTime = (snoozeType, currentDate = new Date()) => {
  const resolve = SNOOZE_RESOLVERS[snoozeType];
  return resolve ? getUnixTime(resolve(currentDate)) : null;
};

export const snoozedReopenTime = snoozedUntil => {
  if (!snoozedUntil) return null;
  const date = new Date(snoozedUntil);
  if (isToday(date)) return format(date, 'h.mmaaa');
  if (!isSameYear(date, new Date())) return format(date, 'd MMM yyyy, h.mmaaa');
  return format(date, 'd MMM, h.mmaaa');
};

export const snoozedReopenTimeToTimestamp = snoozedUntil =>
  snoozedUntil ? getUnixTime(new Date(snoozedUntil)) : null;

const formatSnoozeDate = (snoozeDate, currentDate, locale = 'en') => {
  const sameYear = isSameYear(snoozeDate, currentDate);
  if (isPersian()) {
    return format(snoozeDate, `EEE d MMM${sameYear ? '' : ' yyyy'} h:mm`);
  }
  try {
    const opts = {
      weekday: 'short',
      day: 'numeric',
      month: 'short',
      hour: 'numeric',
      minute: '2-digit',
      hour12: true,
      ...(sameYear ? {} : { year: 'numeric' }),
    };
    return new Intl.DateTimeFormat(locale, opts).format(snoozeDate);
  } catch {
    return sameYear
      ? format(snoozeDate, 'EEE, d MMM, h:mm a')
      : format(snoozeDate, 'EEE, d MMM yyyy, h:mm a');
  }
};

const expandUnit = (num, abbr) => {
  const full = UNIT_MAP[abbr];
  if (!full) return `${num} ${abbr}`;
  return parseFloat(num) === 1
    ? `${num} ${full.replace(/s$/, '')}`
    : `${num} ${full}`;
};

const capitalizeLabel = text => {
  const expanded = text
    .replace(
      /^(\d+)h(\d+)m(?:in)?$/i,
      (_, h, m) => `${expandUnit(h, 'h')} ${expandUnit(m, 'm')}`
    )
    .replace(/^(\d+(?:\.5)?)\s*([a-z]+)$/i, (_, n, u) =>
      UNIT_MAP[u.toLowerCase()] ? expandUnit(n, u.toLowerCase()) : `${n} ${u}`
    );
  return expanded.replace(/^\w/, c => c.toUpperCase());
};

// The parser only knows the Gregorian calendar and weeks from Monday, so it gets the ISO form
// of a Solar Hijri date and of "next week". A date typed without a year is the next such day.
// A time may follow any day: «۲۰ دی ساعت ۱۰:۳۰». Anything after it is left to the parser, as
// «ساعت» also means hour: «۲ ساعت ۳۰ دقیقه»
const toGregorianQuery = (searchText, currentDate, nextWeek) => {
  if (!isPersian()) return searchText;
  const [day, time] = searchText
    .trim()
    .split(/\s+(?:ساعت\s+(?=[\p{Nd}:]+$)|(?=\p{Nd}+:\p{Nd}+$))/u);
  const year = getYear(currentDate);
  const date =
    day === nextWeek
      ? findStartOfNextWeek(currentDate)
      : [year, year + 1]
          .map(typedYear => parsePersianDate(day, typedYear))
          .find(typed => (time ? endOfDay(typed) : typed) > currentDate);
  // The parser takes «دی» for January, so a date that does not exist or has more text is no match.
  if (!date && day.split(/\s+/).some(word => MONTH_NAMES.includes(word))) {
    return '';
  }
  if (!date && !time) return searchText;

  const query = date ? lightFormat(date, 'yyyy-MM-dd') : day;
  return time ? `${query} at ${time}` : query;
};

// The parser adds Gregorian months and years, as for «۲ ماه دیگر».
const inCalendarMonths = (date, query, currentDate = new Date()) => {
  const months = differenceInCalendarMonths(date, currentDate);
  const isWholeMonths =
    /month|year/.test(query) && isSameDay(date, add(currentDate, { months }));
  if (!isPersian() || !isWholeMonths) return date;

  return set(addMonths(currentDate, months), {
    hours: date.getHours(),
    minutes: date.getMinutes(),
    seconds: date.getSeconds(),
  });
};

export const generateSnoozeSuggestions = (
  searchText,
  currentDate = new Date(),
  { translations, locale } = {}
) => {
  const query = toGregorianQuery(
    searchText,
    currentDate,
    translations?.RELATIVE?.NEXT_WEEK
  );
  const suggestions = generateDateSuggestions(query, currentDate, {
    translations,
    locale,
  });
  return suggestions.map(s => {
    const date = inCalendarMonths(s.date, s.query, currentDate);
    return {
      date,
      unixTime: getUnixTime(date),
      query: s.query,
      label:
        query === searchText ? capitalizeLabel(s.label) : searchText.trim(),
      formattedDate: formatSnoozeDate(date, currentDate, locale),
      resolve: () => {
        const parsed = parseDateFromText(s.query)?.date;
        return getUnixTime(parsed ? inCalendarMonths(parsed, s.query) : date);
      },
    };
  });
};

const UNIT_SHORT = {
  minute: 'm',
  minutes: 'm',
  hour: 'h',
  hours: 'h',
  day: 'd',
  days: 'd',
  month: 'mo',
  months: 'mo',
  year: 'y',
  years: 'y',
};

export const shortenSnoozeTime = snoozedUntil => {
  if (!snoozedUntil) return null;
  return snoozedUntil
    .replace(/^in\s+/i, '')
    .replace(
      /\s(minute|hour|day|month|year)s?\b/gi,
      (match, unit) => UNIT_SHORT[unit.toLowerCase()] || match
    );
};
