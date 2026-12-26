// Month and year arithmetic in the calendar of the interface language: Solar Hijri for
// Persian, Gregorian otherwise. Each function works like the date-fns one it is named after.
import * as dateFns from 'date-fns';
import {
  addDays,
  differenceInCalendarDays,
  endOfDay,
  startOfDay,
} from 'date-fns';
import {
  isPersian,
  localizeDigits,
  persianDate,
} from 'shared/helpers/calendar';

const AVERAGE_MONTH = 30.4369;
export const MONTH_NAMES =
  'فروردین اردیبهشت خرداد تیر مرداد شهریور مهر آبان آذر دی بهمن اسفند'.split(
    ' '
  );

const persianMonthIndex = date => {
  const { year, month } = persianDate(date);
  return year * 12 + month;
};

const startOfPersianMonth = date =>
  startOfDay(addDays(date, 1 - persianDate(date).day));

const endOfPersianMonth = date => {
  const inNextMonth = addDays(startOfPersianMonth(date), 31);
  return endOfDay(addDays(inNextMonth, -persianDate(inNextMonth).day));
};

// Stepping from the middle of a month always lands inside the wanted one, because months
// never drift more than a few days from their average length. The day is then clamped.
const addPersianMonths = (date, amount) => {
  const { day } = persianDate(date);
  const middle = addDays(date, 15 - day + Math.round(amount * AVERAGE_MONTH));
  const lastDay = persianDate(endOfPersianMonth(middle)).day;
  const target = addDays(
    startOfPersianMonth(middle),
    Math.min(day, lastDay) - 1
  );
  return addDays(date, differenceInCalendarDays(target, date));
};

const byCalendar =
  (gregorian, persian) =>
  (...args) =>
    (isPersian() ? persian : gregorian)(...args);

export const getYear = byCalendar(
  dateFns.getYear,
  date => persianDate(date).year
);
export const getMonth = byCalendar(
  dateFns.getMonth,
  date => persianDate(date).month
);
export const getDate = byCalendar(
  dateFns.getDate,
  date => persianDate(date).day
);
export const startOfMonth = byCalendar(
  dateFns.startOfMonth,
  startOfPersianMonth
);
export const endOfMonth = byCalendar(dateFns.endOfMonth, endOfPersianMonth);
export const addMonths = byCalendar(dateFns.addMonths, addPersianMonths);
export const differenceInCalendarMonths = byCalendar(
  dateFns.differenceInCalendarMonths,
  (left, right) => persianMonthIndex(left) - persianMonthIndex(right)
);

export const subMonths = (date, amount) => addMonths(date, -amount);
export const addYears = (date, amount) => addMonths(date, amount * 12);
export const subYears = (date, amount) => addYears(date, -amount);
export const setMonth = (date, month) =>
  addMonths(date, month - getMonth(date));
export const setYear = (date, year) => addYears(date, year - getYear(date));
export const isSameMonth = (left, right) =>
  differenceInCalendarMonths(left, right) === 0;

// Saturday for Persian, Monday otherwise.
export const weekStartsOn = () => (isPersian() ? 6 : 1);

// Week 1 is the one that holds 1 Farvardin or 1 January.
export const getWeek = byCalendar(
  date => dateFns.getWeek(date, { weekStartsOn: 1 }),
  date => {
    const weekEnd = dateFns.endOfWeek(date, { weekStartsOn: 6 });
    const newYear = addPersianMonths(
      startOfPersianMonth(weekEnd),
      -persianDate(weekEnd).month
    );
    return (
      dateFns.differenceInCalendarWeeks(weekEnd, newYear, { weekStartsOn: 6 }) +
      1
    );
  }
);

const toLocaleDate = date => date.toLocaleDateString();

// «۱۴۰۵/۱۰/۰۴» for Persian, and the short date of the browser otherwise.
export const formatNumericDate = byCalendar(toLocaleDate, date => {
  // A stored value may be no date at all. That reads "Invalid Date" in every language.
  if (!dateFns.isValid(date)) return toLocaleDate(date);

  const { year, month, day } = persianDate(date);
  const parts = [year, month + 1, day].map(part =>
    String(part).padStart(2, '0')
  );
  return localizeDigits(parts.join('/'));
});

/**
 * Reads a typed Solar Hijri date, such as «۱۴۰۵/۱۰/۴», «۴ دی ۱۴۰۵» or «۴ دی».
 * @param {string} text - Persian, Arabic or Latin digits separated by / - . or spaces.
 * @param {number} [currentYear] - Year for a date typed without one.
 * @returns {Date} Start of that day, or an invalid date when it does not exist.
 */
export const parsePersianDate = (
  text,
  currentYear = persianDate(new Date()).year
) => {
  const typed = text
    .trim()
    .replace(/[۰-۹٠-٩]/g, digit => digit.charCodeAt(0) % 16)
    .replace(/ي/g, 'ی')
    .split(/[/\-.\s]+/);
  const namedMonth = MONTH_NAMES.indexOf(typed[1]) + 1;
  const [year, month, day, ...rest] = (
    namedMonth
      ? [typed[2] ?? currentYear, namedMonth, typed[0], ...typed.slice(3)]
      : typed
  ).map(Number);
  // A later year is a Gregorian one, such as 2026-12-25.
  const isPossible =
    !rest.length && year >= 1000 && year < 1700 && month >= 1 && month <= 12;
  if (!isPossible || !(day >= 1)) return new Date(NaN);

  const now = new Date();
  const wanted = year * 12 + month - 1;
  const start = startOfPersianMonth(
    addPersianMonths(now, wanted - persianMonthIndex(now))
  );
  const date = addDays(start, day - 1);
  return persianMonthIndex(date) === wanted ? date : new Date(NaN);
};
