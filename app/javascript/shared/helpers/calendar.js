import { format as formatGregorian, startOfDay } from 'date-fns';
import { ref } from 'vue';

const current = { locale: ref('en') };

// Each app hands over its i18n locale once. Dates read the ref while rendering,
// so they follow when the language changes.
export const setCalendarLocale = localeRef => {
  current.locale = localeRef;
};

export const isPersian = () => current.locale.value === 'fa';

// For `Intl` calls that otherwise follow the browser language.
export const calendarLocale = () => (isPersian() ? 'fa-IR' : undefined);

// «۱۴۰۵» for Persian. Every other language keeps its digits.
export const localizeDigits = text =>
  isPersian()
    ? String(text).replace(/\d/g, digit => '۰۱۲۳۴۵۶۷۸۹'[digit])
    : text;

/**
 * Keeps a Persian date in order after a text that is not translated yet: the digits after
 * Latin letters would otherwise join them, away from the month, as in "Created ۱ دی".
 * Digits without a Persian word, as in "Showing ۱ - ۴ of ۴ items", belong to the Latin text.
 * An <i18n-t> component hands over a list of nodes instead of a text.
 */
export const separateDate = text =>
  isPersian() && typeof text === 'string'
    ? text.replace(/([A-Za-z][^\p{L}۰-۹]*)(?=[۰-۹]+ [آ-ی])/gu, '$1\u200f')
    : text;

// Created on first use, because the first Persian formatter takes tens of milliseconds
// and no other language should wait for it.
const formatters = {};
const partsOf = (date, locale, options) => {
  formatters[locale] ??= new Intl.DateTimeFormat(locale, options);
  return Object.fromEntries(
    formatters[locale]
      .formatToParts(date)
      .map(({ type, value }) => [type, value])
  );
};

const persianDates = new Map();

/**
 * The Solar Hijri year, month (from 0) and day of a date. Kept for each day, because a
 * calendar asks for the same days many times while it renders.
 */
export const persianDate = date => {
  const key = startOfDay(date).getTime();
  if (!persianDates.has(key)) {
    const { year, month, day } = partsOf(date, 'en-u-ca-persian-nu-latn', {
      year: 'numeric',
      month: 'numeric',
      day: 'numeric',
    });
    persianDates.set(key, { year: +year, month: month - 1, day: +day });
  }
  return persianDates.get(key);
};

// Intl puts the year first once a weekday is included, so the parts are joined here:
// «جمعه ۴ دی ۱۴۰۵، ۱۴:۳۰»
const formatPersian = (date, pattern) => {
  const { weekday, day, month, year, hour, minute } = partsOf(date, 'fa-IR', {
    weekday: 'long',
    day: 'numeric',
    month: 'long',
    year: 'numeric',
    hour: 'numeric',
    minute: '2-digit',
  });
  const words = [
    /E/.test(pattern) && weekday,
    /d/.test(pattern) && day,
    /[ML]/.test(pattern) && month,
    /y/.test(pattern) && year,
  ];
  const time = /[hH]/.test(pattern) && `${hour}:${minute}`;
  return [words.filter(Boolean).join(' '), time].filter(Boolean).join('، ');
};

/**
 * Formats a date for display: in the Solar Hijri calendar for Persian, and with
 * date-fns for every other language. Values sent to the API, CSV files and file
 * names stay Gregorian, so they keep using date-fns directly.
 * @param {Date} date - Date to show.
 * @param {string} pattern - date-fns pattern. Persian keeps its fields, not their order.
 * @returns {string} Formatted date.
 */
export const format = (date, pattern) =>
  isPersian() ? formatPersian(date, pattern) : formatGregorian(date, pattern);

// «۳ ساعت پیش» → «۳ ساعت»
export const withoutSuffix = distance => distance.split(' ', 2).join(' ');

const persianDistances = {
  formatDistance: (token, count, { addSuffix, comparison }) => {
    if (token === 'lessThanXMinutes') return 'اکنون';
    formatters.distance ??= new Intl.RelativeTimeFormat('fa');
    const distance = formatters.distance.format(
      comparison > 0 ? count : -count,
      token.match(/[A-Z][a-z]+$/)[0].toLowerCase() // aboutXHours → hours
    );
    return addSuffix ? distance : withoutSuffix(distance);
  },
};

/**
 * Locale for the date-fns distance functions. date-fns picks the unit and rounds, and
 * `Intl` writes the Persian text. Every other language keeps the date-fns default.
 */
export const distanceLocale = () =>
  isPersian() ? persianDistances : undefined;

export const isSameYear = (first, second) =>
  isPersian()
    ? persianDate(first).year === persianDate(second).year
    : first.getFullYear() === second.getFullYear();
