import {
  format,
  isSameYear,
  isThisYear,
  isToday,
  isYesterday,
  fromUnixTime,
  formatDistanceToNow,
  differenceInDays,
} from 'date-fns';
import faIR from 'date-fns/locale/fa-IR';
import {
  formatLocaleByPattern,
  formatLocaleDate,
  formatLocaleTime,
  getDocumentLocale,
  isPersianLocale,
  toPersianDigits,
} from './localeHelper';
import { getJalaliYear } from './jalaliDateHelper';

const isPersian = () => isPersianLocale(getDocumentLocale());

const hasYearToken = pattern =>
  /(^|[^A-Za-z])(yyyy|yy|y)(?=$|[^A-Za-z])/.test(pattern);

/**
 * Formats a Unix timestamp into a human-readable time format.
 * @param {number} time - Unix timestamp.
 * @param {string} [dateFormat='h:mm a'] - Desired format of the time.
 * @returns {string} Formatted time string.
 */
export const messageStamp = (time, dateFormat, locale) => {
  const unixTime = fromUnixTime(time);
  const pattern = dateFormat || 'h:mm a';
  const currentLocale = locale || getDocumentLocale();
  if (isPersianLocale(currentLocale)) {
    return (
      formatLocaleByPattern(unixTime, pattern, currentLocale) ||
      formatLocaleTime(unixTime, undefined, currentLocale)
    );
  }
  return format(unixTime, pattern);
};

/**
 * Provides a formatted timestamp, adjusting the format based on the current year.
 * @param {number} time - Unix timestamp.
 * @param {string} [dateFormat='MMM d, yyyy'] - Desired date format.
 * @returns {string} Formatted date string.
 */
export const messageTimestamp = (time, dateFormat = 'MMM d, yyyy') => {
  const messageTime = fromUnixTime(time);
  const now = new Date();
  if (isPersian()) {
    const sameJalaliYear = getJalaliYear(messageTime) === getJalaliYear(now);
    // Keep the fields the caller asked for (some callers request a date plus
    // time). Add the year only when the timestamp falls in another Jalali year
    // and the requested format did not already include it.
    const pattern =
      sameJalaliYear || hasYearToken(dateFormat)
        ? dateFormat
        : `yyyy ${dateFormat}`;
    return formatLocaleByPattern(messageTime, pattern) || dateFormat;
  }
  const messageDate = format(messageTime, dateFormat);
  if (!isSameYear(messageTime, now)) {
    return format(messageTime, 'LLL d y, h:mm a');
  }
  return messageDate;
};

/**
 * Formats a Unix timestamp relative to today: the time for today, a caller-
 * supplied label for yesterday, and a date otherwise. The yesterday label is
 * passed in so the caller keeps ownership of translation.
 * @param {number} time - Unix timestamp.
 * @param {string} yesterdayLabel - Localized label shown for yesterday.
 * @returns {string} Formatted timestamp string.
 */
export const relativeDayTimestamp = (time, yesterdayLabel) => {
  const date = fromUnixTime(time);
  if (isToday(date)) {
    return isPersian() ? formatLocaleTime(date) : format(date, 'h:mm a');
  }
  if (isYesterday(date)) return yesterdayLabel;
  if (isPersian()) {
    const currentJalaliYear = getJalaliYear(new Date());
    return getJalaliYear(date) === currentJalaliYear
      ? formatLocaleDate(date, { month: 'long', day: 'numeric' })
      : formatLocaleDate(date, {
          year: 'numeric',
          month: 'long',
          day: 'numeric',
        });
  }
  if (isThisYear(date)) return format(date, 'MMM d');
  return format(date, 'MMM d, yyyy');
};

/**
 * Converts a Unix timestamp to a relative time string (e.g., 3 hours ago).
 * @param {number} time - Unix timestamp.
 * @returns {string} Relative time string.
 */
export const dynamicTime = time => {
  const unixTime = fromUnixTime(time);
  if (isPersian()) {
    const relative = formatDistanceToNow(unixTime, {
      addSuffix: true,
      locale: faIR,
    });
    return toPersianDigits(relative);
  }
  return formatDistanceToNow(unixTime, { addSuffix: true });
};

/**
 * Formats a Unix timestamp into a specified date format.
 * @param {number} time - Unix timestamp.
 * @param {string} [dateFormat='MMM d, yyyy'] - Desired date format.
 * @returns {string} Formatted date string.
 */
export const dateFormat = (time, df = 'MMM d, yyyy') => {
  const unixTime = fromUnixTime(time);
  const localized = formatLocaleByPattern(unixTime, df);
  if (localized !== null) return localized;
  return format(unixTime, df);
};

/**
 * Converts a detailed time description into a shorter format, optionally appending 'ago'.
 * @param {string} time - Detailed time description (e.g., 'a minute ago').
 * @param {boolean} [withAgo=false] - Whether to append 'ago' to the result.
 * @returns {string} Shortened time description.
 */
export const shortTimestamp = (time, withAgo = false) => {
  // This function takes a time string and converts it to a short time string
  // with the following format: 1m, 1h, 1d, 1mo, 1y
  // The function also takes an optional boolean parameter withAgo
  // which will add the word "ago" to the end of the time string
  const suffix = withAgo ? ' ago' : '';
  if (isPersian()) {
    if (/کمتر از یک دقیقه|هم‌اکنون|اکنون/.test(time)) return 'اکنون';
    const match = time.match(
      /^(?:حدود |بیش از |کمتر از )?([\d۰-۹]+)\s+(ثانیه|دقیقه|ساعت|روز|هفته|ماه|سال)/
    );
    if (match) return `${match[1]} ${match[2]}${withAgo ? ' پیش' : ''}`;
    return time;
  }
  const timeMappings = {
    'less than a minute ago': 'now',
    'in less than a minute': 'now',
    'a minute ago': `1m${suffix}`,
    'an hour ago': `1h${suffix}`,
    'a day ago': `1d${suffix}`,
    'a month ago': `1mo${suffix}`,
    'a year ago': `1y${suffix}`,
  };
  // Check if the time string is one of the specific cases
  if (timeMappings[time]) {
    return timeMappings[time];
  }
  const convertToShortTime = time
    .replace(/about|over|almost|/g, '')
    .replace(' minute ago', `m${suffix}`)
    .replace(' minutes ago', `m${suffix}`)
    .replace(' hour ago', `h${suffix}`)
    .replace(' hours ago', `h${suffix}`)
    .replace(' day ago', `d${suffix}`)
    .replace(' days ago', `d${suffix}`)
    .replace(' month ago', `mo${suffix}`)
    .replace(' months ago', `mo${suffix}`)
    .replace(' year ago', `y${suffix}`)
    .replace(' years ago', `y${suffix}`);
  return convertToShortTime;
};

/**
 * Formats a duration in seconds into mm:ss or hh:mm:ss.
 * @param {number|string} durationInSeconds - Duration in seconds.
 * @returns {string} Formatted duration string. Empty string for invalid input.
 */
export const formatDuration = durationInSeconds => {
  if (durationInSeconds === null || durationInSeconds === undefined) return '';

  const totalSeconds = Number(durationInSeconds);
  if (Number.isNaN(totalSeconds) || totalSeconds < 0) return '';

  const hours = Math.floor(totalSeconds / 3600);
  const minutes = Math.floor((totalSeconds % 3600) / 60);
  const seconds = totalSeconds % 60;

  const mm = minutes.toString().padStart(2, '0');
  const ss = seconds.toString().padStart(2, '0');
  if (hours > 0) {
    return `${hours.toString().padStart(2, '0')}:${mm}:${ss}`;
  }
  return `${mm}:${ss}`;
};

/**
 * Calculates the difference in days between now and a given timestamp.
 * @param {Date} now - Current date/time.
 * @param {number} timestampInSeconds - Unix timestamp in seconds.
 * @returns {number} Number of days difference.
 */
export const getDayDifferenceFromNow = (now, timestampInSeconds) => {
  const date = new Date(timestampInSeconds * 1000);
  return differenceInDays(now, date);
};

/**
 * Checks if more than 24 hours have passed since a given timestamp.
 * Useful for determining if retry/refresh actions should be disabled.
 * @param {number} timestamp - Unix timestamp.
 * @returns {boolean} True if more than 24 hours have passed.
 */
export const hasOneDayPassed = timestamp => {
  if (!timestamp) return true; // Defensive check
  return getDayDifferenceFromNow(new Date(), timestamp) >= 1;
};
